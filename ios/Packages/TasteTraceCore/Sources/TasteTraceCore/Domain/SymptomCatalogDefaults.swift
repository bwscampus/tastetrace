import Foundation
import TasteTraceAPI

/// Mirrors api/app/domain/catalog.py so the grid renders before the
/// catalog request returns.
public enum SymptomCatalogDefaults {
    public static let items: [SymptomCatalogItem] = [
        .init(key: "acid_reflux", name: "Acid Reflux", emoji: "🔥", bodyRegion: "Upper Gastric", subtypes: [
            .init(key: "acid_reflux.heartburn", name: "Heartburn", emoji: "🔥", bodyRegion: "Upper Gastric"),
            .init(key: "acid_reflux.regurgitation", name: "Regurgitation", emoji: "↩️", bodyRegion: "Upper Gastric"),
            .init(key: "acid_reflux.sour_taste", name: "Sour Taste", emoji: "🍋", bodyRegion: "Upper Gastric"),
            .init(key: "acid_reflux.trouble_swallowing", name: "Trouble Swallowing", emoji: "😣", bodyRegion: "Upper Gastric"),
        ]),
        .init(key: "bloating", name: "Bloating", emoji: "🎈", bodyRegion: "Abdomen", subtypes: [
            .init(key: "bloating.gas", name: "Gas", emoji: "💨", bodyRegion: "Abdomen"),
            .init(key: "bloating.belching", name: "Belching", emoji: "😮‍💨", bodyRegion: "Abdomen"),
            .init(key: "bloating.distension", name: "Visible Distension", emoji: "🎈", bodyRegion: "Abdomen"),
        ]),
        .init(key: "abnormal_bowel", name: "Abnormal Bowel", emoji: "🚽", bodyRegion: "Lower GI Tract", subtypes: [
            .init(key: "abnormal_bowel.diarrhea", name: "Diarrhea", emoji: "💧", bodyRegion: "Lower GI Tract"),
            .init(key: "abnormal_bowel.constipation", name: "Constipation", emoji: "🧱", bodyRegion: "Lower GI Tract"),
            .init(key: "abnormal_bowel.loose_stools", name: "Loose Stools", emoji: "🚽", bodyRegion: "Lower GI Tract"),
            .init(key: "abnormal_bowel.urgency", name: "Urgency", emoji: "⏱️", bodyRegion: "Lower GI Tract"),
            .init(key: "abnormal_bowel.mucus", name: "Mucus in Stool", emoji: "🫧", bodyRegion: "Lower GI Tract"),
        ]),
        .init(key: "nausea", name: "Nausea", emoji: "🤢", bodyRegion: "Stomach", subtypes: [
            .init(key: "nausea.vomiting", name: "Vomiting", emoji: "🤮", bodyRegion: "Stomach"),
            .init(key: "nausea.dry_heaving", name: "Dry Heaving", emoji: "😖", bodyRegion: "Stomach"),
            .init(key: "nausea.loss_of_appetite", name: "Loss of Appetite", emoji: "🍽️", bodyRegion: "Stomach"),
        ]),
        .init(key: "stomach_pain", name: "Stomach Pain", emoji: "😫", bodyRegion: "Abdomen", subtypes: [
            .init(key: "stomach_pain.cramping", name: "Cramping", emoji: "🌀", bodyRegion: "Abdomen"),
            .init(key: "stomach_pain.sharp_pain", name: "Sharp Pain", emoji: "⚡️", bodyRegion: "Abdomen"),
            .init(key: "stomach_pain.dull_ache", name: "Dull Ache", emoji: "😩", bodyRegion: "Abdomen"),
        ]),
        .init(key: "skin_flare", name: "Skin Flare-ups", emoji: "🔴", bodyRegion: "Dermatological", subtypes: [
            .init(key: "skin_flare.hives", name: "Hives", emoji: "🔴", bodyRegion: "Dermatological"),
            .init(key: "skin_flare.rash", name: "Rash", emoji: "🟥", bodyRegion: "Dermatological"),
            .init(key: "skin_flare.eczema", name: "Eczema", emoji: "🩹", bodyRegion: "Dermatological"),
            .init(key: "skin_flare.itching", name: "Itching", emoji: "🫳", bodyRegion: "Dermatological"),
            .init(key: "skin_flare.acne", name: "Acne", emoji: "🔺", bodyRegion: "Dermatological"),
            .init(key: "skin_flare.flushing", name: "Flushing", emoji: "😳", bodyRegion: "Dermatological"),
        ]),
        .init(key: "headache", name: "Headache", emoji: "🤕", bodyRegion: "Neurological", subtypes: [
            .init(key: "headache.migraine", name: "Migraine", emoji: "🌩️", bodyRegion: "Neurological"),
            .init(key: "headache.tension", name: "Tension Headache", emoji: "🤕", bodyRegion: "Neurological"),
            .init(key: "headache.sinus", name: "Sinus Pressure", emoji: "👃", bodyRegion: "Neurological"),
        ]),
        .init(key: "mouth_throat", name: "Mouth & Throat", emoji: "👄", bodyRegion: "Oral", subtypes: [
            .init(key: "mouth_throat.itchy_mouth", name: "Itchy Mouth", emoji: "👄", bodyRegion: "Oral"),
            .init(key: "mouth_throat.tingling_lips", name: "Tingling Lips", emoji: "💋", bodyRegion: "Oral"),
            .init(key: "mouth_throat.mouth_ulcers", name: "Mouth Ulcers", emoji: "⚪️", bodyRegion: "Oral"),
            .init(key: "mouth_throat.sore_throat", name: "Sore Throat", emoji: "🗣️", bodyRegion: "Oral"),
        ]),
        .init(key: "focus_behavior", name: "Focus & Behavior", emoji: "🧠", bodyRegion: "Behavioral", subtypes: [
            .init(key: "focus_behavior.trouble_focusing", name: "Trouble Focusing", emoji: "🎯", bodyRegion: "Behavioral"),
            .init(key: "focus_behavior.hyperactivity", name: "Hyperactivity", emoji: "⚡️", bodyRegion: "Behavioral"),
            .init(key: "focus_behavior.restlessness", name: "Restlessness", emoji: "🔄", bodyRegion: "Behavioral"),
            .init(key: "focus_behavior.irritability", name: "Irritability", emoji: "😠", bodyRegion: "Behavioral"),
            .init(key: "focus_behavior.mood_swings", name: "Mood Swings", emoji: "🎭", bodyRegion: "Behavioral"),
            .init(key: "focus_behavior.anxiety", name: "Anxiety", emoji: "😟", bodyRegion: "Behavioral"),
            .init(key: "focus_behavior.low_mood", name: "Low Mood", emoji: "😞", bodyRegion: "Behavioral"),
            .init(key: "focus_behavior.meltdowns", name: "Meltdowns", emoji: "😭", bodyRegion: "Behavioral"),
        ]),
        .init(key: "fatigue", name: "Fatigue", emoji: "😴", bodyRegion: "Whole Body"),
        .init(key: "brain_fog", name: "Brain Fog", emoji: "🌫️", bodyRegion: "Neurological"),
        .init(key: "dizziness", name: "Dizziness", emoji: "😵‍💫", bodyRegion: "Neurological"),
        .init(key: "joint_pain", name: "Joint Pain", emoji: "🦴", bodyRegion: "Musculoskeletal"),
        .init(key: "palpitations", name: "Heart Palpitations", emoji: "💓", bodyRegion: "Cardiovascular"),
    ]

    /// Every loggable symptom: the grid's items and their specifics.
    public static let allItems: [SymptomCatalogItem] = items.flatMap { [$0] + $0.subtypes }

    public static func item(forKey key: String?) -> SymptomCatalogItem? {
        allItems.first { $0.key == key }
    }

    /// Emoji for a stored symptom, falling back to the catalog by key.
    public static func emoji(for symptom: Symptom) -> String {
        symptom.emoji ?? item(forKey: symptom.catalogKey)?.emoji ?? "⚡️"
    }
}
