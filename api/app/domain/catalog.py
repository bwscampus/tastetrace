"""The built-in symptom grid, mirrored in the iOS app.

General symptoms carry specifics (subtypes): Abnormal Bowel → Diarrhea,
Constipation, … A specific is logged as a symptom of its own, under its own
name and key, so the trigger analysis can tell diarrhea from constipation.
"""

import re
from dataclasses import dataclass


@dataclass(frozen=True)
class CatalogEntry:
    key: str
    name: str
    emoji: str
    body_region: str
    subtypes: tuple["CatalogEntry", ...] = ()
    parent_key: str | None = None


def _entry(key: str, name: str, emoji: str, region: str, *specifics: tuple[str, str, str]) -> CatalogEntry:
    """A grid symptom; each specific is (key suffix, name, emoji) and shares the parent's region."""
    return CatalogEntry(
        key,
        name,
        emoji,
        region,
        tuple(CatalogEntry(f"{key}.{suffix}", sub_name, sub_emoji, region, (), key) for suffix, sub_name, sub_emoji in specifics),
    )


SYMPTOM_CATALOG: tuple[CatalogEntry, ...] = (
    _entry(
        "acid_reflux", "Acid Reflux", "🔥", "Upper Gastric",
        ("heartburn", "Heartburn", "🔥"),
        ("regurgitation", "Regurgitation", "↩️"),
        ("sour_taste", "Sour Taste", "🍋"),
        ("trouble_swallowing", "Trouble Swallowing", "😣"),
    ),
    _entry(
        "bloating", "Bloating", "🎈", "Abdomen",
        ("gas", "Gas", "💨"),
        ("belching", "Belching", "😮‍💨"),
        ("distension", "Visible Distension", "🎈"),
    ),
    _entry(
        "abnormal_bowel", "Abnormal Bowel", "🚽", "Lower GI Tract",
        ("diarrhea", "Diarrhea", "💧"),
        ("constipation", "Constipation", "🧱"),
        ("loose_stools", "Loose Stools", "🚽"),
        ("urgency", "Urgency", "⏱️"),
        ("mucus", "Mucus in Stool", "🫧"),
    ),
    _entry(
        "nausea", "Nausea", "🤢", "Stomach",
        ("vomiting", "Vomiting", "🤮"),
        ("dry_heaving", "Dry Heaving", "😖"),
        ("loss_of_appetite", "Loss of Appetite", "🍽️"),
    ),
    _entry(
        "stomach_pain", "Stomach Pain", "😫", "Abdomen",
        ("cramping", "Cramping", "🌀"),
        ("sharp_pain", "Sharp Pain", "⚡️"),
        ("dull_ache", "Dull Ache", "😩"),
    ),
    _entry(
        "skin_flare", "Skin Flare-ups", "🔴", "Dermatological",
        ("hives", "Hives", "🔴"),
        ("rash", "Rash", "🟥"),
        ("eczema", "Eczema", "🩹"),
        ("itching", "Itching", "🫳"),
        ("acne", "Acne", "🔺"),
        ("flushing", "Flushing", "😳"),
    ),
    _entry(
        "headache", "Headache", "🤕", "Neurological",
        ("migraine", "Migraine", "🌩️"),
        ("tension", "Tension Headache", "🤕"),
        ("sinus", "Sinus Pressure", "👃"),
    ),
    _entry(
        "mouth_throat", "Mouth & Throat", "👄", "Oral",
        ("itchy_mouth", "Itchy Mouth", "👄"),
        ("tingling_lips", "Tingling Lips", "💋"),
        ("mouth_ulcers", "Mouth Ulcers", "⚪️"),
        ("sore_throat", "Sore Throat", "🗣️"),
    ),
    _entry(
        "focus_behavior", "Focus & Behavior", "🧠", "Behavioral",
        ("trouble_focusing", "Trouble Focusing", "🎯"),
        ("hyperactivity", "Hyperactivity", "⚡️"),
        ("restlessness", "Restlessness", "🔄"),
        ("irritability", "Irritability", "😠"),
        ("mood_swings", "Mood Swings", "🎭"),
        ("anxiety", "Anxiety", "😟"),
        ("low_mood", "Low Mood", "😞"),
        ("meltdowns", "Meltdowns", "😭"),
    ),
    _entry("fatigue", "Fatigue", "😴", "Whole Body"),
    _entry("brain_fog", "Brain Fog", "🌫️", "Neurological"),
    _entry("dizziness", "Dizziness", "😵‍💫", "Neurological"),
    _entry("joint_pain", "Joint Pain", "🦴", "Musculoskeletal"),
    _entry("palpitations", "Heart Palpitations", "💓", "Cardiovascular"),
)

# Every loggable symptom: the grid's entries and their specifics.
_ALL: tuple[CatalogEntry, ...] = tuple(
    item for entry in SYMPTOM_CATALOG for item in (entry, *entry.subtypes)
)


def catalog_by_key(key: str | None) -> CatalogEntry | None:
    return next((item for item in _ALL if item.key == key), None)


def catalog_by_name(name: str) -> CatalogEntry | None:
    lowered = name.strip().lower()
    return next((item for item in _ALL if item.name.lower() == lowered), None)


def custom_symptom_key(name: str) -> str:
    """Stable key for a user-defined symptom, e.g. "custom:brain-fog"."""
    slug = re.sub(r"[^a-z0-9]+", "-", name.strip().lower()).strip("-")
    return f"custom:{slug or 'symptom'}"
