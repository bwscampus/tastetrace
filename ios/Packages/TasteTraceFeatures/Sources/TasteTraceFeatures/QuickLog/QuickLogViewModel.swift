import Foundation
import Observation
import TasteTraceAPI
import TasteTraceCore

/// Quick Log: pick symptoms from the grid with an intensity each, log them all at once.
@Observable
@MainActor
final class QuickLogViewModel {
    var catalog: [SymptomCatalogItem] = SymptomCatalogDefaults.items
    var customItems: [CustomSymptom] = []
    /// Selected symptoms keyed by catalog key → intensity 1-5.
    var selections: [String: Int] = [:]
    /// The specifics picked under a selected general symptom: parent key → subtype keys.
    /// When any are picked, those are logged instead of the general symptom.
    var specifics: [String: Set<String>] = [:]
    var timestamp: Date
    var timeEdited = false
    var durationMinutes: Int?
    var notes = ""
    var search = ""
    var isBusy = false
    var error: String?
    var completed = false
    /// Set when any symptom just logged was severe, so the screen can direct
    /// the person to medical care. The disclaimer promises this happens.
    var severeGuidance: String?

    private let env: AppEnvironment

    init(env: AppEnvironment, date: Date) {
        self.env = env
        let now = Date()
        timestamp = env.dateMath.isSameDay(date, now) ? now : env.dateMath.combine(day: date, time: now)
        timeEdited = !env.dateMath.isSameDay(date, now)
    }

    var math: DateMath { env.dateMath }

    /// Grid = defaults + custom symptoms, filtered by the search text. A
    /// search for a specific ("vomit") finds the card it sits under.
    var gridItems: [SymptomCatalogItem] {
        let all = catalog
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return all }
        return all.filter { item in
            ([item] + item.subtypes).contains { $0.name.lowercased().contains(query) }
                || (item.bodyRegion ?? "").lowercased().contains(query)
        }
    }

    /// True when the search names a symptom that isn't in the grid yet.
    var canCreateCustom: Bool {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return query.count >= 2 && !catalog.flatMap { [$0] + $0.subtypes }.contains { $0.name.lowercased() == query }
    }

    /// How many symptoms will be logged: each picked specific counts on its own.
    var selectedCount: Int {
        selections.keys.reduce(0) { $0 + max(1, specifics[$1]?.count ?? 0) }
    }
    var loggingForLabel: String { timeEdited ? Formatting.time(timestamp, math: math) : "Just Now" }

    func loadCatalog() async {
        if let fetched = try? await env.run({ try await env.api.symptomCatalog() }) {
            customItems = fetched.custom
            catalog = Self.gridCatalog(serverDefaults: fetched.defaults, custom: fetched.custom)
        }
    }

    /// The grid from what the server sent. A server that predates specifics
    /// (no subtypes anywhere) is still running the old six-symptom list, so the
    /// built-in list is used instead; the server logs whatever name it is sent.
    nonisolated static func gridCatalog(serverDefaults: [SymptomCatalogItem], custom: [CustomSymptom]) -> [SymptomCatalogItem] {
        let serverHasSpecifics = serverDefaults.contains { !$0.subtypes.isEmpty }
        let defaults = serverHasSpecifics ? serverDefaults : SymptomCatalogDefaults.items
        // A custom symptom someone added before it became a default would
        // otherwise show twice; logging by name keeps their history together.
        let defaultNames = Set(defaults.flatMap { [$0] + $0.subtypes }.map { $0.name.lowercased() })
        return defaults + custom.map(\.catalogItem).filter { !defaultNames.contains($0.name.lowercased()) }
    }

    func toggle(_ item: SymptomCatalogItem) {
        if selections[item.key] != nil {
            selections[item.key] = nil
            specifics[item.key] = nil
        } else {
            selections[item.key] = 3
        }
    }

    /// Picking a specific also selects the card it belongs to.
    func toggleSpecific(_ subtype: SymptomCatalogItem, of item: SymptomCatalogItem) {
        if selections[item.key] == nil { selections[item.key] = 3 }
        var picked = specifics[item.key] ?? []
        if picked.contains(subtype.key) { picked.remove(subtype.key) } else { picked.insert(subtype.key) }
        specifics[item.key] = picked.isEmpty ? nil : picked
    }

    func setIntensity(_ level: Int, for item: SymptomCatalogItem) {
        selections[item.key] = level
    }

    func createCustomSymptom() async {
        let name = search.trimmingCharacters(in: .whitespaces)
        guard canCreateCustom else { return }
        do {
            let created = try await env.run { try await env.api.createCustomSymptom(NewCustomSymptom(name: name)) }
            customItems.append(created)
            catalog.append(created.catalogItem)
            selections[created.key] = 3
            search = ""
        } catch let apiError as APIError { error = apiError.message } catch { self.error = error.localizedDescription }
    }

    func submit() async {
        guard !selections.isEmpty else { error = "Tap at least one symptom."; return }
        isBusy = true
        error = nil
        defer { isBusy = false }
        let items = catalog.flatMap { item -> [SymptomBatch.Item] in
            guard let intensity = selections[item.key] else { return [] }
            let picked = item.subtypes.filter { specifics[item.key]?.contains($0.key) == true }
            return (picked.isEmpty ? [item] : picked).map {
                SymptomBatch.Item(name: $0.name, catalogKey: $0.key, intensity: intensity)
            }
        }
        do {
            _ = try await env.run {
                try await env.api.createSymptoms(SymptomBatch(timestamp: timestamp, tz: math.tzIdentifier, durationMinutes: durationMinutes,
                                                              notes: notes.isEmpty ? nil : notes, items: items))
            }
            await env.entries.invalidate(math.dayString(timestamp))
            // Shown before the screen closes, not after: this is the one moment
            // the person is definitely looking.
            if SevereSymptomGuidance.applies(toIntensities: items.map(\.intensity)) {
                severeGuidance = SevereSymptomGuidance.message
            } else {
                completed = true
            }
        } catch let apiError as APIError { error = apiError.message } catch { self.error = error.localizedDescription }
    }

    /// Dismissing the guidance is what finishes the flow.
    func acknowledgeSevereGuidance() {
        severeGuidance = nil
        completed = true
    }
}
