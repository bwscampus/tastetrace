"""Finding a packaged food by the number under its barcode.

Open Food Facts first (no key needed), then USDA FoodData Central's Branded
Foods when USDA_API_KEY is set and the first had no ingredient list.

Only the number leaves this server: nothing about who scanned it. Nothing is
stored either; like a photo, a result is a draft the person checks first.
"""

import asyncio
import logging
import re
from dataclasses import dataclass, field

import httpx

from app.barcode.label import MAX_INGREDIENTS, dietary_flags, parse_ingredients
from app.config import settings

logger = logging.getLogger("app.barcode")

OFF_URL = "https://world.openfoodfacts.org/api/v2/product/{code}"
OFF_FIELDS = (
    "product_name,product_name_en,ingredients_text,ingredients_text_en,allergens_tags"
)
USDA_URL = "https://api.nal.usda.gov/fdc/v1/foods/search"

MAX_NAME_CHARS = 120
MAX_LABEL_CHARS = 10_000

NOT_FOUND = "We couldn't find that barcode. Type the food in instead."
UNREACHABLE = "Barcode lookup isn't working right now. Type the food in instead."
NO_INGREDIENTS = "We found this food, but not its ingredients. Add them from the label."
TRUNCATED = (
    f"This label is long, so only the first {MAX_INGREDIENTS} ingredients were added."
)


@dataclass
class Product:
    name: str
    ingredients: list[str]
    source: str
    allergen_tags: list[str] = field(default_factory=list)


@dataclass
class LookupResult:
    product: Product | None = None
    message: str | None = None


def _check_digit_ok(digits: str) -> bool:
    body, check = digits[:-1], int(digits[-1])
    total = sum(int(d) * (3 if i % 2 == 0 else 1) for i, d in enumerate(reversed(body)))
    return (10 - total % 10) % 10 == check


def _expand_upce(code: str) -> str:
    """The short barcode on cans and small packs, as the UPC-A it stands for."""
    system, d, check = code[0], code[1:7], code[7]
    if d[5] in "012":
        body = d[:2] + d[5] + "0000" + d[2:5]
    elif d[5] == "3":
        body = d[:3] + "00000" + d[3:5]
    elif d[5] == "4":
        body = d[:4] + "00000" + d[4]
    else:
        body = d[:5] + "0000" + d[5]
    return system + body + check


def normalize_barcode(raw: str) -> str | None:
    """A retail barcode as 13 digits (8 for EAN-8), or None if it isn't one."""
    digits = re.sub(r"[\s-]", "", raw)
    if not re.fullmatch(r"[0-9]+", digits):
        return None
    if len(digits) == 14 and digits[0] == "0":
        digits = digits[1:]
    if len(digits) == 8:
        # EAN-8 never starts with 0 on a retail product, and UPC-E nearly always does
        if digits[0] != "0":
            return digits if _check_digit_ok(digits) else None
        digits = _expand_upce(digits)
    if len(digits) not in (12, 13) or not int(digits) or not _check_digit_ok(digits):
        return None
    return digits.zfill(13)


def _text(value: object, limit: int) -> str:
    return re.sub(r"\s+", " ", value).strip()[:limit] if isinstance(value, str) else ""


async def _open_food_facts(client: httpx.AsyncClient, code: str) -> Product | None:
    response = await client.get(
        OFF_URL.format(code=code),
        params={"fields": OFF_FIELDS},
        headers={"User-Agent": settings.FOOD_LOOKUP_USER_AGENT},
    )
    if response.status_code == 404:
        return None
    response.raise_for_status()
    product = response.json().get("product")
    if not product:
        return None
    label = product.get("ingredients_text_en") or product.get("ingredients_text")
    return Product(
        name=_text(
            product.get("product_name_en") or product.get("product_name"), MAX_NAME_CHARS
        ),
        ingredients=parse_ingredients(_text(label, MAX_LABEL_CHARS)),
        source="open_food_facts",
        allergen_tags=[t for t in product.get("allergens_tags") or [] if isinstance(t, str)],
    )


async def _usda(client: httpx.AsyncClient, code: str) -> Product | None:
    # Manufacturers submit the same number with 12, 13 or 14 digits.
    significant = code.lstrip("0")
    variants = {significant.zfill(n) for n in (12, 13, 14)}
    response = await client.get(
        USDA_URL,
        params={"query": " ".join(sorted(variants)), "dataType": "Branded", "pageSize": 10},
        headers={"X-Api-Key": settings.USDA_API_KEY or ""},
    )
    response.raise_for_status()
    for food in response.json().get("foods") or []:
        # It is a text search, so near misses come back too.
        if str(food.get("gtinUpc") or "").lstrip("0") != significant:
            continue
        name = _text(food.get("description"), MAX_NAME_CHARS)
        return Product(
            # "CHEETOS, CRUNCHY": a comma in a meal's name would split it into two foods
            name=re.sub(r"\s*,\s*", " ", name).title() if name.isupper() else name,
            ingredients=parse_ingredients(_text(food.get("ingredients"), MAX_LABEL_CHARS)),
            source="usda",
        )
    return None


def _client_factory() -> httpx.AsyncClient:
    """Seam for the tests: the only place the HTTP client is constructed."""
    return httpx.AsyncClient(timeout=settings.BARCODE_TIMEOUT_SECONDS)


async def look_up(code: str) -> LookupResult:
    """Never raises: every failure is a message that points at typing instead."""
    sources = [_open_food_facts]
    if settings.USDA_API_KEY:
        sources.append(_usda)

    named: Product | None = None
    failed = False
    async with _client_factory() as client:
        for source in sources:
            try:
                async with asyncio.timeout(settings.BARCODE_TIMEOUT_SECONDS):
                    product = await source(client, code)
            except Exception as error:
                # The type only: the message can hold the URL, and so the food.
                logger.warning("%s lookup failed: %s", source.__name__, type(error).__name__)
                failed = True
                continue
            if product is None:
                continue
            if product.ingredients:
                product.name = product.name or (named.name if named else "")
                message = TRUNCATED if len(product.ingredients) > MAX_INGREDIENTS else None
                return LookupResult(product, message)
            if product.name and named is None:
                named = product
    if named:
        return LookupResult(named, NO_INGREDIENTS)
    return LookupResult(message=UNREACHABLE if failed else NOT_FOUND)


def flags_for(product: Product) -> dict[str, bool]:
    return dietary_flags(product.ingredients, product.allergen_tags)
