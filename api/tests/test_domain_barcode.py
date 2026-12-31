"""Barcode numbers, and printed labels turned into ingredients."""

import pytest

from app.barcode.label import dietary_flags, parse_ingredients
from app.barcode.lookup import normalize_barcode


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        ("028400589864", "0028400589864"),  # UPC-A
        ("0028400589864", "0028400589864"),  # the same, as iOS reports it
        ("0 28400 58986 4", "0028400589864"),
        ("3017620422003", "3017620422003"),  # EAN-13
        ("00028400589864", "0028400589864"),  # GTIN-14 of a single item
        ("04963406", "0049000006346"),  # UPC-E, a can of Coke
        ("96385074", "96385074"),  # EAN-8
        ("028400589865", None),  # wrong check digit
        ("000000000000", None),
        ("12345", None),
        ("https://x.example/1", None),
        ("٠٢٨٤٠٠٥٨٩٨٦٤", None),  # digits to Python, not to a barcode
    ],
)
def test_barcodes_are_checked_and_normalized(raw, expected):
    assert normalize_barcode(raw) == expected


def test_nested_oils_and_enriched_flours():
    """Cheetos. Corn oil must not come out as corn."""
    names = parse_ingredients(
        "Enriched Corn Meal (Corn Meal, Ferrous Sulfate, Niacin), Vegetable Oil (Corn, "
        "Canola, and/or Sunflower 0il), Cheese Seasoning (Whey, Cheddar Cheese [Milk, "
        "Salt], Maltodextrin [Made from Corn], Citric Acid. Artificial Color [Yellow 6]), and Salt."
    )
    assert names == [
        "corn meal", "ferrous sulfate", "niacin", "corn oil", "canola oil", "sunflower oil",
        "cheese seasoning", "whey", "cheddar cheese", "milk", "salt", "maltodextrin",
        "citric acid", "yellow 6",
    ]
    assert "corn" not in names


def test_percentages_groups_and_notes():
    assert parse_ingredients(
        "Ingredients: sugar, HAZELNUTS (13%), skimmed _MILK_ powder (8.7%), "
        "emulsifiers: lecithins (SOYA), palm and/or canola oil, "
        "potassium benzoate (to protect taste), tocopherols (antioxidant)."
    ) == [
        "sugar", "hazelnuts", "skimmed milk powder", "lecithins", "soya",
        "palm oil", "canola oil", "potassium benzoate", "tocopherols",
    ]


def test_the_two_percent_line_keeps_its_ingredients():
    assert parse_ingredients(
        "WHEAT FLOUR, CONTAINS 2% OR LESS OF: SALT, YEAST, MONO - AND DIGLYCERIDES."
    ) == ["wheat flour", "salt", "yeast", "mono- and diglycerides"]


def test_organic_sub_ingredients_survive():
    assert parse_ingredients("crisp rice (organic brown rice, sea salt), oats (organic)") == [
        "crisp rice", "organic brown rice", "sea salt", "oats",
    ]


@pytest.mark.parametrize(
    "statement",
    [
        "May contain traces of nuts.",
        "Contains milk and soy.",
        "CONTAINS: MILK, WHEAT.",
        "Made in a facility that also processes peanuts.",
    ],
)
def test_allergy_statements_are_not_ingredients(statement):
    assert parse_ingredients(f"Oats, salt. {statement}") == ["oats", "salt"]


@pytest.mark.parametrize("text", ["", None, "   ", "((((", "))),,,", "(" * 5000])
def test_broken_labels_do_not_crash(text):
    assert parse_ingredients(text) == []


def test_flags():
    def on(*names, tags=()):
        return {k for k, v in dietary_flags(list(names), list(tags)).items() if v}

    assert on("wheat flour") == {"gluten", "grains"}
    assert on("whey") == {"dairy"}
    assert on("almonds") == {"nuts"}
    assert on("coconut milk", "cocoa butter", "peanut-free", "cream of tartar") == set()
    assert on("corn oil", "buckwheat", "nutmeg") == set()
    assert on("corn syrup") == {"sugar"}
    assert on("gluten-free oats") == {"grains"}
    assert on("natural flavor", tags=["en:milk", "en:soybeans"]) == {"dairy"}
