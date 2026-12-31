"""The barcode route: where it looks, what it sends, and what it logs."""

import logging

import httpx
import pytest

from app.barcode import lookup
from app.config import settings
from tests.conftest_project import register_and_login

CODE = "028400589864"
OFF_FOUND = {
    "status": 1,
    "product": {
        "product_name": "Cheetos Crunchy",
        "ingredients_text": "Corn Meal, Whey, Salt",
        "allergens_tags": ["en:milk"],
    },
}
OFF_NO_LABEL = {"status": 1, "product": {"product_name": "Cheetos Crunchy"}}
USDA_FOUND = {
    "foods": [
        {"gtinUpc": "111111111117", "description": "OTHER", "ingredients": "SAND"},
        {
            "gtinUpc": "00028400589864",
            "description": "CHEETOS, CRUNCHY",
            "ingredients": "CORN MEAL, WHEY.",
        },
    ]
}


@pytest.fixture
def upstream(monkeypatch):
    """Answers in place of the two databases, and records what they were sent."""
    calls: list[httpx.Request] = []

    def use(off=(404, {}), usda=(200, {"foods": []})):
        def handle(request: httpx.Request) -> httpx.Response:
            calls.append(request)
            answer = off if "openfoodfacts" in request.url.host else usda
            if isinstance(answer, Exception):
                raise answer
            return httpx.Response(answer[0], json=answer[1])

        monkeypatch.setattr(
            lookup,
            "_client_factory",
            lambda: httpx.AsyncClient(transport=httpx.MockTransport(handle)),
        )
        return calls

    return use


@pytest.fixture
def usda_key(monkeypatch):
    monkeypatch.setattr(settings, "USDA_API_KEY", "usda-test-key")


async def scan(client, code=CODE):
    auth = await register_and_login(client, "taylor@example.com")
    return await client.post("/api/foods/barcode", headers=auth, json={"barcode": code})


async def test_a_product_comes_back_ready_for_the_editor(client, upstream):
    calls = upstream(off=(200, OFF_FOUND))
    response = await scan(client)
    assert response.status_code == 200, response.text
    assert response.json() == {
        "found": True,
        "name": "Cheetos Crunchy",
        "ingredients": [
            {"name": "corn meal", "cookMethod": None},
            {"name": "whey", "cookMethod": None},
            {"name": "salt", "cookMethod": None},
        ],
        "containsGluten": False,
        "containsDairy": True,
        "containsGrains": True,
        "containsSugar": False,
        "containsNuts": False,
        "source": "open_food_facts",
        "message": None,
    }
    assert len(calls) == 1
    assert calls[0].url.path == "/api/v2/product/0028400589864"


async def test_usda_is_skipped_without_a_key(client, upstream, monkeypatch):
    monkeypatch.setattr(settings, "USDA_API_KEY", None)
    calls = upstream()
    body = (await scan(client)).json()
    assert body["found"] is False and body["message"] == lookup.NOT_FOUND
    assert len(calls) == 1


@pytest.mark.parametrize(
    "off", [(404, {}), (200, OFF_NO_LABEL), (500, {}), httpx.ConnectError("down")]
)
async def test_usda_fills_in_when_open_food_facts_cannot(client, upstream, usda_key, off):
    calls = upstream(off=off, usda=(200, USDA_FOUND))
    body = (await scan(client)).json()
    assert body["source"] == "usda"
    assert body["name"] == "Cheetos Crunchy"
    assert [i["name"] for i in body["ingredients"]] == ["corn meal", "whey"]
    # In a header: a key in the URL ends up in other people's logs.
    assert calls[1].headers["x-api-key"] == "usda-test-key"
    assert "usda-test-key" not in str(calls[1].url)


async def test_a_food_without_a_label_still_gives_its_name(client, upstream, usda_key):
    upstream(off=(200, OFF_NO_LABEL))
    body = (await scan(client)).json()
    assert body["found"] is True and body["name"] == "Cheetos Crunchy"
    assert body["ingredients"] == [] and body["message"] == lookup.NO_INGREDIENTS


async def test_an_outage_is_not_reported_as_an_unknown_food(client, upstream):
    upstream(off=httpx.ConnectError("down"))
    body = (await scan(client)).json()
    assert body["found"] is False and body["message"] == lookup.UNREACHABLE


async def test_a_long_label_is_cut_to_what_a_meal_accepts(client, upstream):
    label = ", ".join(f"spice blend {chr(97 + i // 26)}{chr(97 + i % 26)}" for i in range(70))
    upstream(off=(200, {"product": {"product_name": "Mix", "ingredients_text": label}}))
    body = (await scan(client)).json()
    assert len(body["ingredients"]) == 50 and body["message"] == lookup.TRUNCATED


async def test_a_bad_number_never_leaves_the_server(client, upstream):
    calls = upstream()
    assert (await scan(client, "028400589865")).status_code == 400
    assert calls == []


async def test_it_needs_a_token(client, upstream):
    calls = upstream()
    response = await client.post("/api/foods/barcode", json={"barcode": CODE})
    assert response.status_code == 401
    assert calls == []


async def test_what_was_scanned_is_never_logged(client, upstream, usda_key, caplog):
    caplog.set_level(logging.INFO)
    upstream(off=(200, OFF_FOUND))
    await scan(client)
    upstream(off=httpx.ConnectError(f"failed for {CODE}"), usda=(200, USDA_FOUND))
    await client.post(
        "/api/foods/barcode",
        headers=await register_and_login(client, "second@example.com"),
        json={"barcode": CODE},
    )
    assert "Barcode lookup" in caplog.text
    assert "28400589864" not in caplog.text and "Cheetos" not in caplog.text


async def test_it_is_rate_limited(client, upstream):
    upstream(off=(200, OFF_FOUND))
    auth = await register_and_login(client, "taylor@example.com")
    codes = [
        (await client.post("/api/foods/barcode", headers=auth, json={"barcode": CODE})).status_code
        for _ in range(21)
    ]
    assert codes[:20] == [200] * 20 and codes[20] == 429
