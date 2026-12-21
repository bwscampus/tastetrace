import Foundation
import Observation
import TasteTraceAPI
import TasteTraceCore

/// How the user wants their journal shared; stored on the profile as the raw value.
enum DataSharingChoice: String, CaseIterable, Identifiable {
    case `private`, practitioner, research

    var id: String { rawValue }

    var title: String {
        switch self {
        case .private: return "Keep it private"
        case .practitioner: return "Share with my care team"
        case .research: return "Contribute anonymized data"
        }
    }

    var detail: String {
        switch self {
        case .private: return "Only you see your journal. You can still export it yourself at any time."
        case .practitioner: return "Get practitioner-ready reports to send to your doctor or dietitian."
        case .research: return "Help improve pattern detection with de-identified data. Your name and email are never included."
        }
    }
}

/// The first-run questions shown once after an account is created.
@Observable
@MainActor
final class OnboardingViewModel {
    enum Step: Int, CaseIterable {
        case about, purpose, allergies, sharing, meals, triggers, disclaimer

        var title: String {
            switch self {
            case .about: return "About you"
            case .purpose: return "What brings you to TasteTrace?"
            case .allergies: return "Any known food allergies?"
            case .sharing: return "How should your data be shared?"
            case .meals: return "When do you usually eat?"
            case .triggers: return "How sure before we flag a trigger?"
            case .disclaimer: return "Before you start"
            }
        }

        var subtitle: String {
            switch self {
            case .about: return "Confirm the name and email on your account."
            case .purpose: return "Pick as many as apply. We'll tailor your digests to what you're after."
            case .allergies: return "We'll flag these whenever they show up in a meal you log. Skip this if you have none."
            case .sharing: return "You can change this anytime in your profile."
            case .meals: return "We'll nudge you to log each meal shortly after you eat."
            case .triggers: return "The minimum number of flares before a food can be called a trigger."
            case .disclaimer: return "Please read this and agree before you begin."
            }
        }
    }

    static let purposeOptions = [
        "Find foods that trigger my symptoms",
        "Manage a diagnosed condition (IBS, celiac, reflux…)",
        "Run an elimination diet",
        "Keep a log for my doctor or dietitian",
        "Understand my eating habits",
    ]
    static let otherPurpose = "Something else"

    /// Common allergens, worded so the watchlist's substring match catches them
    /// in ingredient names ("peanut" matches "peanut butter").
    static let allergyOptions = ["peanut", "tree nut", "milk", "egg", "wheat", "gluten", "soy", "fish", "shellfish", "sesame"]

    var step: Step = .about
    var firstName: String
    var lastName: String
    let email: String
    var purposes: Set<String> = []
    var customPurpose = ""
    /// Known allergies, lowercased; saved to the ingredient watchlist on finish.
    var allergies: [String] = []
    var customAllergy = ""
    var sharing: DataSharingChoice?
    var breakfastTime: Date
    var lunchTime: Date
    var dinnerTime: Date
    var mealRemindersEnabled = true
    /// The person has checked the reminder times; changing a time clears it.
    var mealTimesConfirmed = false
    var minTriggerCount = UserSettings().minTriggerCount
    var isSaving = false
    var error: String?

    // The disclaimer is fetched, never bundled: a copy here could drift from the
    // server's, and then someone would be agreeing to wording they never saw.
    var disclaimer: Disclaimer?
    var disclaimerLoadFailed = false
    var disclaimerAgreed = false

    private let env: AppEnvironment

    init(env: AppEnvironment) {
        self.env = env
        let user = env.session.user
        firstName = user?.firstName ?? ""
        lastName = user?.lastName ?? ""
        email = user?.email ?? ""
        let defaults = UserSettings()
        breakfastTime = ReminderScheduler.date(fromHHMM: defaults.breakfastTime, math: env.dateMath)
        lunchTime = ReminderScheduler.date(fromHHMM: defaults.lunchTime, math: env.dateMath)
        dinnerTime = ReminderScheduler.date(fromHHMM: defaults.dinnerTime, math: env.dateMath)
    }

    var stepNumber: Int { step.rawValue + 1 }
    var stepCount: Int { Step.allCases.count }
    var isFirstStep: Bool { step == Step.allCases.first }
    var isLastStep: Bool { step == Step.allCases.last }

    func toggleAllergy(_ option: String) {
        if let index = allergies.firstIndex(of: option) { allergies.remove(at: index) } else { allergies.append(option) }
    }

    /// Adds the typed allergy, if any, to the list.
    func addCustomAllergy() {
        let name = customAllergy.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        customAllergy = ""
        guard !name.isEmpty, !allergies.contains(name) else { return }
        allergies.append(name)
    }

    func togglePurpose(_ option: String) {
        if purposes.contains(option) { purposes.remove(option) } else { purposes.insert(option) }
    }

    /// The purposes saved to the profile, in list order and joined with "; ": each chosen
    /// option, plus the typed answer for "Something else".
    var resolvedPurpose: String {
        var answers = Self.purposeOptions.filter(purposes.contains)
        if purposes.contains(Self.otherPurpose) {
            let custom = customPurpose.trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty { answers.append(custom) }
        }
        return answers.joined(separator: "; ")
    }

    var canContinue: Bool {
        guard !isSaving else { return false }
        switch step {
        case .about: return !firstName.trimmingCharacters(in: .whitespaces).isEmpty
        case .purpose: return !resolvedPurpose.isEmpty
        case .allergies: return true
        case .sharing: return sharing != nil
        case .meals: return mealTimesConfirmed || !mealRemindersEnabled
        case .triggers: return true
        // Both conditions matter: the text has to have loaded, so nobody can
        // agree to something the app could not display.
        case .disclaimer: return disclaimer != nil && disclaimerAgreed
        }
    }

    /// Loads the wording. Called when the step appears, and again on retry.
    func loadDisclaimer() async {
        guard disclaimer == nil else { return }
        disclaimerLoadFailed = false
        do {
            disclaimer = try await env.run { try await env.api.disclaimer() }
        } catch {
            // Deliberately not recoverable by carrying on: there is nothing to
            // agree to until this arrives.
            disclaimerLoadFailed = true
        }
    }

    /// When each check-in will arrive, e.g. "9:15 AM", for the confirmation on the meals step.
    func reminderTime(after meal: Date) -> String {
        let f = DateFormatter()
        f.calendar = env.dateMath.calendar; f.timeZone = env.dateMath.timeZone
        f.timeStyle = .short; f.dateStyle = .none
        return f.string(from: meal.addingTimeInterval(TimeInterval(ReminderScheduler.checkInDelayMinutes * 60)))
    }

    func back() {
        error = nil
        if let previous = Step(rawValue: step.rawValue - 1) { step = previous }
    }

    func next() async {
        guard canContinue else { return }
        error = nil
        if step == .allergies { addCustomAllergy() }
        if let following = Step(rawValue: step.rawValue + 1) {
            step = following
        } else {
            await finish()
        }
    }

    /// Saves the answers, schedules the meal reminders and marks onboarding done.
    func finish() async {
        isSaving = true
        defer { isSaving = false }
        let math = env.dateMath
        do {
            let settings = try await env.run {
                try await env.api.updateSettings(SettingsPatch(
                    minTriggerCount: minTriggerCount,
                    mealCheckInsEnabled: mealRemindersEnabled,
                    breakfastTime: ReminderScheduler.hhmm(from: breakfastTime, math: math),
                    lunchTime: ReminderScheduler.hhmm(from: lunchTime, math: math),
                    dinnerTime: ReminderScheduler.hhmm(from: dinnerTime, math: math)
                ))
            }
            // Asks for notification permission when reminders are on
            await env.reminders.sync(settings: settings, math: math)
            // Allergies go on the ingredient watchlist, so the meal logger flags
            // them. Adding is an upsert, so a retry after a failure is safe.
            if !allergies.isEmpty {
                for allergy in allergies {
                    _ = try await env.run { try await env.api.addToWatchlist(allergy, source: "allergy") }
                }
                if let items = try? await env.run({ try await env.api.watchlist() }) { await env.watchlist.replace(items) }
            }
            _ = try await env.run {
                try await env.api.updateProfile(ProfilePatch(
                    firstName: firstName.trimmingCharacters(in: .whitespaces),
                    lastName: lastName.trimmingCharacters(in: .whitespaces),
                    discoveryPurpose: resolvedPurpose,
                    dataSharing: sharing?.rawValue,
                    // The version actually shown, so the record matches the text.
                    acceptDisclaimerVersion: disclaimer?.version,
                    onboardingCompleted: true
                ))
            }
            // Swaps the root view over to the tabs
            await env.session.refreshUser()
            if env.session.user?.needsOnboarding == true {
                error = "Your answers were saved, but the TasteTrace server didn't confirm onboarding is done. It may need updating. Please try again shortly."
            }
        } catch let apiError as APIError {
            error = apiError.message
        } catch {
            self.error = error.localizedDescription
        }
    }

    func signOut() async { await env.session.signOut() }
}
