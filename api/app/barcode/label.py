"""Turning a printed ingredient list into ingredients worth comparing.

Labels nest: "Vegetable Oil (Corn, Canola), Cheese Seasoning (Whey, ...)". Each
name that comes out of here is later weighed against the person's symptoms, so
the rules lean towards never naming something the food does not contain: corn
oil is not corn, "(made from corn)" is a note, and "may contain nuts" is not an
ingredient at all.
"""

import re

MAX_INGREDIENTS = 50  # what a meal accepts
MAX_NAME_CHARS = 60

MAX_DEPTH = 6  # brackets inside brackets; real labels stop at three

_OPEN, _CLOSE = "([{", ")]}"

# A statement about the list rather than part of it.
_STATEMENT = re.compile(
    r"^(may (also )?contain|contains?:|contains? (?!.*\d ?%)|allergen|allergy|"
    r"manufactured|made (in|on) a|produced (in|on) a|processed (in|on) a|"
    r"not a significant)",
)
# Words in brackets that explain the ingredient instead of naming one.
_NOTE = re.compile(
    r"^((by|to|for|from|as|with|made|derived|processed|added|used|source of)\b|"
    r"(an? )?(preservatives?|colou?r(ing|ed)?|flavou?r(ing)?|antioxidants?|"
    r"emulsifiers?|thickeners?|stabili[sz]ers?|sweeteners?|anticaking agent|"
    r"dough conditioners?|organic|dried|ground)$)"
)
# Labels for a group: what matters is what is inside it.
_GROUP = re.compile(
    r"^(leavening( agents?)?|emulsifiers?|preservatives?|(artificial |natural )?"
    r"colou?rs?( added)?|colou?ring|acidity regulators?|acidulants?|raising agents?|"
    r"stabili[sz]ers?|thickeners?|sweeteners?|antioxidants?|seasoning|"
    r"dough conditioners?|vitamins?( and| &)? ?minerals?|ingredients?)$"
)
_LESS_THAN = re.compile(
    r"^(and )?(contains |contain )?((less than|under) )?\d+([.,]\d+)? ?%( or less| or fewer)?"
    r"( of)?( each of)?( the following)?( ingredients)?:?\s*"
)
_PERCENT = re.compile(r"[<~≈]?\s*\d+([.,]\d+)?\s*%")


def _split(text: str) -> list[tuple[str, bool]]:
    """Split on commas, semicolons and full stops that are outside brackets.

    Each piece comes with whether a full stop ended it.
    """
    parts, depth, start = [], 0, 0
    for i, ch in enumerate(text):
        if ch in _OPEN:
            depth += 1
        elif ch in _CLOSE:
            depth = max(0, depth - 1)
        elif depth == 0 and (
            ch == ";"
            # "8,7%" and "1.5%" are numbers, "St. John" does not come up
            or (ch in ",." and not (text[i - 1 : i].isdigit() and text[i + 1 : i + 2].isdigit()))
        ):
            # "S. Thermophilus": an initial, not the end of a sentence
            if ch == "." and re.search(r"(^|[\s,(])\w$", text[:i]):
                continue
            parts.append((text[start:i].strip(), ch == "."))
            start = i + 1
    parts.append((text[start:].strip(), True))
    return parts


def _bracket(part: str) -> tuple[str, str]:
    """("cheddar cheese", "milk, salt") from "cheddar cheese [milk, salt]"."""
    start = next((i for i, ch in enumerate(part) if ch in _OPEN), -1)
    if start == -1:
        return part, ""
    depth = 0
    for i in range(start, len(part)):
        if part[i] in _OPEN:
            depth += 1
        elif part[i] in _CLOSE:
            depth -= 1
            if depth == 0:
                return f"{part[:start]} {part[i + 1:]}", part[start + 1 : i]
    return part[:start], part[start + 1 :]  # never closed: a truncated label


def _clean(name: str) -> str:
    name = _LESS_THAN.sub("", name.strip())
    name = _PERCENT.sub(" ", name)
    name = re.sub(r"[_*†‡•°\"()\[\]{}]", " ", name).replace("0il", "oil")
    name = re.sub(r"\bmono\s*-?\s*and\b", "mono- and", name)
    name = re.sub(r"\s+", " ", name).strip(" .:;,-/&")
    name = re.sub(r"^(and/or|and|or|contains?) ", "", name)
    return name[:MAX_NAME_CHARS].strip()


def _alternatives(name: str) -> list[str]:
    """"palm and/or canola oil" is palm oil and canola oil."""
    options = [o.strip() for o in re.split(r"\s+(?:and/or|or)\s+", name) if o.strip()]
    if len(options) > 1 and re.search(r"\boils?$", name):
        options = [_as_oil(o) for o in options]
    return options


def _as_oil(name: str) -> str:
    return name if re.search(r"\boils?$", name) else f"{name} oil"


def _expand(part: str, depth: int = 0) -> list[str]:
    head, inner = _bracket(part)
    if depth >= MAX_DEPTH:
        inner = ""
    if ":" in head and not inner:
        # "emulsifier: lecithin"
        return _expand(head.split(":", 1)[1], depth)
    if ":" in head:
        head = head.split(":", 1)[1] or head
    name = _clean(head)
    children = [
        child
        for piece, _ in _split(inner)
        if piece and not _NOTE.match(piece) and not _PERCENT.fullmatch(piece)
        for child in _expand(piece, depth + 1)
    ]
    if not name or _GROUP.match(name):
        return children
    if re.search(r"\boils?$", name) and children:
        return [_as_oil(child) for child in children]
    if re.match(r"^(a )?(b )?vitamin\b", name):
        return [re.sub(r"^a b ", "b ", name)]  # its chemical name adds nothing
    if any(child in name for child in children):
        return children  # "enriched corn meal (corn meal, iron)"
    return [*_alternatives(name), *children]


def parse_ingredients(text: str) -> list[str]:
    """Lowercase ingredient names, in label order, without repeats."""
    text = re.sub(r"\s+", " ", text or "").strip().lower()
    text = re.sub(r"^ingredients?\s*:\s*", "", text)
    names: dict[str, None] = {}
    in_statement = False
    for index, (part, ends_sentence) in enumerate(_split(text)):
        # "Contains: milk, wheat." is one statement, commas and all. A list that
        # opens with "Contains:" is just the list.
        skip = in_statement or bool(index and _STATEMENT.match(part))
        in_statement = skip and not ends_sentence
        if skip or not part:
            continue
        for name in _expand(part):
            # A whole sentence is marketing or directions, not an ingredient.
            if len(name) > 1 and len(name.split()) <= 8 and not name.isdigit():
                names.setdefault(name)
    return list(names)


# ── Dietary flags ───────────────────────────────────────────────────────────

_PLANT = r"(?<!coconut )(?<!almond )(?<!soy )(?<!oat )(?<!rice )(?<!cashew )"
_NOT_DAIRY_BUTTER = r"(?<!cocoa )(?<!shea )(?<!peanut )(?<!nut )(?<!almond )(?<!cashew )(?<!apple )"
_FLAGS = {
    "gluten": re.compile(r"\b(wheat|barley|rye|malt|semolina|spelt|farro|durum|seitan|gluten)\b"),
    "dairy": re.compile(
        rf"\b(whey|casein|caseinate|lactose|cheese|ghee|buttermilk|{_PLANT}(milk|yogh?urt)"
        rf"|{_PLANT}cream(?! of tartar)|{_NOT_DAIRY_BUTTER}butter)\b"
    ),
    "grains": re.compile(
        r"\b(wheat|barley|rye|oats?|rice|corn ?meal|corn|cornstarch|corn ?flour|millet|"
        r"sorghum|spelt|farro|semolina|durum|bulgur)\b(?! (syrup|oil))"
    ),
    "sugar": re.compile(
        r"\b(sugars?|syrups?|honey|molasses|dextrose|fructose|glucose|sucrose|agave|cane juice)\b"
    ),
    "nuts": re.compile(
        r"\b(almonds?|cashews?|walnuts?|pecans?|pistachios?|hazelnuts?|macadamias?|"
        r"brazil nuts?|pine nuts?|peanuts?|tree nuts?)\b"
    ),
}
_FREE = re.compile(r"\b(gluten|wheat|dairy|lactose|sugar|nut|peanut|grain)[ -]free\b")
_ALLERGEN_TAGS = {
    "en:gluten": "gluten", "en:milk": "dairy", "en:nuts": "nuts", "en:peanuts": "nuts",
}


def dietary_flags(ingredients: list[str], allergen_tags: list[str]) -> dict[str, bool]:
    names = [_FREE.sub("", name) for name in ingredients]
    found = {flag: any(p.search(n) for n in names) for flag, p in _FLAGS.items()}
    for tag in allergen_tags:
        if flag := _ALLERGEN_TAGS.get(tag):
            found[flag] = True
    return found
