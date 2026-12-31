import XCTest
@testable import TasteTraceFeatures
@testable import TasteTraceAPI
@testable import TasteTraceCore

final class AuthViewModelTests: XCTestCase {
    @MainActor
    func testSubmitGatingAndErrorMapping() async {
        let transport = StubTransport(status: 401, body: "Unauthorized")
        let session = AuthSession.make(baseURL: URL(string: "https://api.example")!, tokenStore: InMemoryTokenStore(), transport: transport)
        let model = AuthViewModel(session: session)
        XCTAssertEqual(model.mode, .signUp)
        model.mode = .signIn

        XCTAssertFalse(model.canSubmit)
        model.email = "a@b.co"; model.password = "short"
        XCTAssertFalse(model.canSubmit)
        model.password = "longenough"
        XCTAssertTrue(model.canSubmit)

        await model.submit()
        XCTAssertEqual(model.error, "Incorrect email or password.")
        XCTAssertEqual(transport.requests.last?.url?.path, "/api/auth/bearer/login")
    }
}

final class StubTransport: Transport, @unchecked Sendable {
    let status: Int
    let body: String
    var requests: [URLRequest] = []
    init(status: Int, body: String) { self.status = status; self.body = body }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

final class ReminderSchedulerTests: XCTestCase {
    func testCheckInsFollowTheSavedMealTimes() {
        let settings = UserSettings(breakfastTime: "07:45", lunchTime: "12:00", dinnerTime: "23:40")
        let times = ReminderScheduler.checkInTimes(for: settings)
        XCTAssertEqual(times.map { "\($0.slot) \($0.hour):\($0.minute)" }, ["breakfast 8:0", "lunch 12:15", "dinner 23:55"])
        XCTAssertEqual(ReminderScheduler.checkInSummary(for: UserSettings()), "9:15 • 13:15 • 19:15")
    }

    func testCheckInsSkipPastTimesAndMealsAlreadyLogged() {
        let math = DateMath(timeZone: TimeZone(identifier: "UTC")!)
        let now = math.calendar.date(from: DateComponents(year: 2026, month: 10, day: 13, hour: 10))!
        let schedule = ReminderScheduler.checkInSchedule(for: UserSettings(), from: now, math: math, loggedToday: ["lunch"])
        // Breakfast's 9:15 has passed and lunch is logged, so today only dinner is left
        XCTAssertEqual(schedule.prefix(2).map { $0.id }, ["tastetrace.checkin.dinner.2026-10-13", "tastetrace.checkin.breakfast.2026-10-14"])
        XCTAssertEqual(schedule.count, 1 + 3 * (ReminderScheduler.checkInDays - 1))
    }

    func testQuietHoursHandleWindowsThatCrossMidnight() {
        let overnight = QuietHours(enabled: true, start: "22:00", end: "07:00")
        XCTAssertTrue(overnight.contains(hour: 23, minute: 30))
        XCTAssertTrue(overnight.contains(hour: 6, minute: 59))
        XCTAssertFalse(overnight.contains(hour: 7, minute: 0))
        XCTAssertFalse(overnight.contains(hour: 12, minute: 0))

        let afternoon = QuietHours(enabled: true, start: "13:00", end: "14:00")
        XCTAssertTrue(afternoon.contains(hour: 13, minute: 15))
        XCTAssertFalse(afternoon.contains(hour: 14, minute: 0))

        XCTAssertFalse(QuietHours(enabled: false, start: "00:00", end: "23:59").contains(hour: 12, minute: 0))
    }

    func testCheckInsInsideQuietHoursAreNotScheduled() {
        let math = DateMath(timeZone: TimeZone(identifier: "UTC")!)
        let now = math.calendar.date(from: DateComponents(year: 2026, month: 10, day: 13, hour: 6))!
        // Lunch check-ins (13:15) fall in the window; breakfast and dinner don't
        let quiet = QuietHours(enabled: true, start: "13:00", end: "14:00")
        let schedule = ReminderScheduler.checkInSchedule(for: UserSettings(), from: now, math: math, quietHours: quiet)
        XCTAssertFalse(schedule.contains { $0.slot == "lunch" })
        XCTAssertEqual(schedule.count, 2 * ReminderScheduler.checkInDays)
    }

    func testQuietHoursRoundTripThroughDefaults() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "quiet-hours-test"))
        defaults.removePersistentDomain(forName: "quiet-hours-test")
        XCTAssertEqual(QuietHours.load(from: defaults), .off)
        let saved = QuietHours(enabled: true, start: "21:30", end: "06:45")
        saved.save(to: defaults)
        XCTAssertEqual(QuietHours.load(from: defaults), saved)
    }

    func testSettingsSavedBeforeMealTimesStillDecode() throws {
        let json = #"{"timezone":"UTC","correlationWindowHours":24,"minTriggerCount":2,"minConfidence":50,"streakMealsPerDay":2,"nudgeTime":"20:30","nudgesEnabled":true,"mealCheckInsEnabled":false}"#
        let settings = try JSONCoding.decoder.decode(UserSettings.self, from: Data(json.utf8))
        XCTAssertEqual([settings.breakfastTime, settings.lunchTime, settings.dinnerTime], ["09:00", "13:00", "19:00"])
    }
}

final class MealPhotoRecognitionTests: XCTestCase {
    @MainActor
    private func model() -> LogMealViewModel {
        let session = AuthSession.make(
            baseURL: URL(string: "https://api.example")!,
            tokenStore: InMemoryTokenStore(),
            transport: StubTransport(status: 200, body: "{}")
        )
        return LogMealViewModel(env: AppEnvironment(session: session), date: Date())
    }

    private func read(
        recognized: Bool = true,
        name: String = "Chicken burrito bowl",
        ingredients: [IngredientDetail] = [IngredientDetail(name: "chicken", cookMethod: "grilled")],
        mealCategory: MealType? = .lunch,
        confidence: String = "high",
        message: String? = nil,
        gluten: Bool = false,
        dairy: Bool = true,
        grains: Bool = true
    ) -> MealPhotoRecognition {
        MealPhotoRecognition(
            recognized: recognized, name: name, ingredients: ingredients,
            mealCategory: mealCategory, containsGluten: gluten, containsDairy: dairy,
            containsGrains: grains, containsSugar: false, containsNuts: false,
            confidence: confidence, kind: "meal", model: "gpt-6-astra", message: message
        )
    }

    @MainActor
    func testARecognitionPreFillsAFoodAndGoesToTheEditorRatherThanLogging() {
        let model = model()
        model.apply(read())

        XCTAssertEqual(model.items.count, 1)
        XCTAssertEqual(model.items[0].name, "Chicken burrito bowl")
        XCTAssertEqual(model.items[0].ingredients, [IngredientDetail(name: "chicken", cookMethod: "grilled")])
        XCTAssertEqual(model.items[0].origin, .photo)
        XCTAssertEqual(model.items[0].photoConfidence, "high")
        // Straight to the editor, so the person checks it before anything is sent
        XCTAssertEqual(model.path, [.verify])
        XCTAssertFalse(model.completed, "a recognition must never log by itself")
        XCTAssertEqual(model.photoState, .idle)
    }

    @MainActor
    func testATypedFoodStartsWithTheIngredientsItsNameMentions() {
        let model = model()
        model.newFoodName = "Chicken salad"
        model.addNewFood()
        XCTAssertEqual(model.items[0].ingredients, [IngredientDetail(name: "chicken")])
        XCTAssertTrue(model.items[0].ingredientsFromName)

        model.newFoodName = "Pad thai"
        model.addNewFood()
        XCTAssertEqual(model.items[1].ingredients, [])
        XCTAssertFalse(model.items[1].ingredientsFromName)
    }

    @MainActor
    func testTheGuessedCategoryIsAdoptedOnlyWhenNobodyChoseOne() {
        let auto = model()
        auto.apply(read(mealCategory: .dinner))
        XCTAssertEqual(auto.mealType, .dinner)

        let chosen = model()
        chosen.chooseMealType(.breakfast)
        chosen.apply(read(mealCategory: .dinner))
        XCTAssertEqual(chosen.mealType, .breakfast, "a guess must not overwrite a deliberate choice")
    }

    @MainActor
    func testTheDietaryFlagsAreUnionedIntoTheOnesAlreadySet() {
        let model = model()
        model.flags = [.nuts]
        model.apply(read(gluten: true, dairy: true, grains: false))
        XCTAssertEqual(model.flags, [.nuts, .gluten, .dairy])
    }

    @MainActor
    func testAnUnreadablePhotoLeavesTheTypedPathAlone() {
        let model = model()
        model.newFoodName = "half-typed pasta"
        model.apply(read(recognized: false, name: "", ingredients: [], message: "We couldn't read that photo."))

        XCTAssertTrue(model.items.isEmpty)
        XCTAssertEqual(model.newFoodName, "half-typed pasta", "whatever they were typing must survive")
        XCTAssertEqual(model.photoState, .failed("We couldn't read that photo."))
        XCTAssertEqual(model.path, [], "a failure must not navigate anywhere")
    }

    @MainActor
    func testARecognitionWithABlankNameIsTreatedAsAFailure() {
        let model = model()
        model.apply(read(name: "   "))
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNotNil(model.photoError)
    }

    @MainActor
    func testDismissingTheErrorClearsIt() {
        let model = model()
        model.apply(read(recognized: false, name: "", message: "nope"))
        XCTAssertNotNil(model.photoError)
        model.dismissPhotoError()
        XCTAssertNil(model.photoError)
        XCTAssertEqual(model.photoState, .idle)
    }

    @MainActor
    func testAFailedReadSurfacesTheServersOwnWording() async {
        let transport = StubTransport(status: 503, body: #"{"detail":"Photo recognition isn't available right now. Type the meal in instead."}"#)
        let session = AuthSession.make(baseURL: URL(string: "https://api.example")!, tokenStore: InMemoryTokenStore(), transport: transport)
        let model = LogMealViewModel(env: AppEnvironment(session: session), date: Date())

        await model.recognize(jpeg: Data([0xFF, 0xD8, 0xFF]), kind: .meal)

        XCTAssertEqual(model.photoError, "Photo recognition isn't available right now. Type the meal in instead.")
        XCTAssertTrue(model.items.isEmpty)
    }
}

final class BarcodeLookupTests: XCTestCase {
    private static let found = #"{"found":true,"name":"Cheetos Crunchy","ingredients":[{"name":"corn meal"},{"name":"whey"}],"containsGluten":false,"containsDairy":true,"containsGrains":true,"containsSugar":false,"containsNuts":false,"source":"open_food_facts","message":null}"#

    @MainActor
    private func makeModel(status: Int = 200, body: String = BarcodeLookupTests.found) -> (LogMealViewModel, StubTransport) {
        let transport = StubTransport(status: status, body: body)
        let session = AuthSession.make(baseURL: URL(string: "https://api.example")!, tokenStore: InMemoryTokenStore(), transport: transport)
        let model = LogMealViewModel(env: AppEnvironment(session: session), date: Date())
        model.openBarcodeSheet()
        return (model, transport)
    }

    @MainActor
    func testAScanPreFillsAFoodAndGoesToTheEditorRatherThanLogging() async {
        let (model, _) = makeModel()
        model.flags = [.nuts]
        await model.lookUp(barcode: "0028400589864")

        XCTAssertEqual(model.items.map(\.name), ["Cheetos Crunchy"])
        XCTAssertEqual(model.items[0].ingredients.map(\.name), ["corn meal", "whey"])
        XCTAssertEqual(model.items[0].origin, .barcode)
        XCTAssertEqual(model.items[0].barcodeSource, "Open Food Facts")
        XCTAssertEqual(model.flags, [.nuts, .dairy, .grain])
        XCTAssertEqual(model.path, [.verify])
        XCTAssertFalse(model.showBarcodeSheet)
        XCTAssertFalse(model.completed, "a scan must never log by itself")
    }

    @MainActor
    func testANameTypedFirstIsKept() async {
        let (model, _) = makeModel()
        model.newFoodName = "Afternoon chips"
        await model.lookUp(barcode: "0028400589864")
        XCTAssertEqual(model.items.map(\.name), ["Afternoon chips"])
        XCTAssertEqual(model.newFoodName, "")
    }

    @MainActor
    func testAMissKeepsTheScannerOpenAndTheTypedNameIntact() async {
        let (model, _) = makeModel(status: 400, body: #"{"detail":"That isn't a food barcode."}"#)
        model.newFoodName = "half-typed chips"
        await model.lookUp(barcode: "0028400589865")
        XCTAssertEqual(model.barcodeError, "That isn't a food barcode.")
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(model.showBarcodeSheet)
        XCTAssertEqual(model.newFoodName, "half-typed chips")

        model.apply(BarcodeProduct(found: false, message: "We couldn't find that barcode."))
        XCTAssertEqual(model.barcodeError, "We couldn't find that barcode.")
        XCTAssertEqual(model.path, [])
    }

    @MainActor
    func testRepeatScansDuringALookupAndResultsAfterCancelAreIgnored() async {
        let (busy, transport) = makeModel()
        busy.barcodeState = .lookingUp
        await busy.lookUp(barcode: "0028400589864")
        XCTAssertTrue(transport.requests.isEmpty)

        let (cancelled, _) = makeModel()
        cancelled.showBarcodeSheet = false
        await cancelled.lookUp(barcode: "0028400589864")
        XCTAssertTrue(cancelled.items.isEmpty)
        XCTAssertEqual(cancelled.barcodeState, .idle)
    }
}

final class MealPhotoEncodingTests: XCTestCase {
    func testALargePhotoIsScaledDownToTheLongEdge() {
        let fitted = MealPhotoEncoding.fittedSize(for: CGSize(width: 4032, height: 3024))
        XCTAssertEqual(max(fitted.width, fitted.height), MealPhotoEncoding.maxEdge)
        // Aspect ratio holds, so nothing is squashed
        XCTAssertEqual(fitted.width / fitted.height, 4032.0 / 3024.0, accuracy: 0.01)
    }

    func testATallPhotoIsScaledByItsHeight() {
        let fitted = MealPhotoEncoding.fittedSize(for: CGSize(width: 1000, height: 5000))
        XCTAssertEqual(fitted.height, MealPhotoEncoding.maxEdge)
        XCTAssertEqual(fitted.width, 314, accuracy: 1)
    }

    func testASmallPhotoIsLeftAlone() {
        let size = CGSize(width: 800, height: 600)
        XCTAssertEqual(MealPhotoEncoding.fittedSize(for: size), size, "never enlarge; there is nothing to gain")
        XCTAssertEqual(MealPhotoEncoding.scale(for: size), 1)
    }

    func testAZeroSizeDoesNotDivideByZero() {
        XCTAssertEqual(MealPhotoEncoding.scale(for: .zero), 1)
    }
}

final class SevereSymptomGuidanceTests: XCTestCase {
    func testSevereIntensitiesTriggerTheGuidance() {
        XCTAssertTrue(SevereSymptomGuidance.applies(toIntensities: [4]))
        XCTAssertTrue(SevereSymptomGuidance.applies(toIntensities: [5]))
        // One severe symptom among mild ones still counts
        XCTAssertTrue(SevereSymptomGuidance.applies(toIntensities: [1, 2, 5]))
    }

    func testMilderIntensitiesDoNot() {
        XCTAssertFalse(SevereSymptomGuidance.applies(toIntensities: [1, 2, 3]))
        XCTAssertFalse(SevereSymptomGuidance.applies(toIntensities: []))
    }

    func testTheThresholdAgreesWithTheSeverityScale() {
        // If these drift, the guidance fires at the wrong point and the
        // onboarding disclaimer's promise becomes wrong in one direction.
        XCTAssertEqual(SeverityMapping.severity(forIntensity: SevereSymptomGuidance.threshold), "Severe")
        XCTAssertNotEqual(SeverityMapping.severity(forIntensity: SevereSymptomGuidance.threshold - 1), "Severe")
    }

    func testTheMessageDirectsToMedicalCare() {
        // The disclaimer says users are "directed within the app to seek medical
        // attention"; this is the text that has to honour it.
        XCTAssertTrue(SevereSymptomGuidance.message.contains("doctor"))
        XCTAssertTrue(SevereSymptomGuidance.message.contains("medical attention"))
    }
}

final class OnboardingDisclaimerTests: XCTestCase {
    @MainActor
    private func model(transport: StubTransport) -> OnboardingViewModel {
        let session = AuthSession.make(
            baseURL: URL(string: "https://api.example")!,
            tokenStore: InMemoryTokenStore(),
            transport: transport
        )
        return OnboardingViewModel(env: AppEnvironment(session: session))
    }

    @MainActor
    func testTheDisclaimerStepIsLastAndBlocksUntilAgreed() async {
        let transport = StubTransport(status: 200, body: #"{"version":"2026-10-08","text":"Not a diagnostic tool."}"#)
        let model = model(transport: transport)

        XCTAssertEqual(OnboardingViewModel.Step.allCases.last, .disclaimer)

        model.step = .disclaimer
        XCTAssertFalse(model.canContinue, "nothing loaded yet, so there is nothing to agree to")

        await model.loadDisclaimer()
        XCTAssertEqual(model.disclaimer?.version, "2026-10-08")
        XCTAssertFalse(model.canContinue, "loaded, but not yet agreed")

        model.disclaimerAgreed = true
        XCTAssertTrue(model.canContinue)
    }

    @MainActor
    func testAgreementCannotBeGivenWhenTheTextFailedToLoad() async {
        let transport = StubTransport(status: 503, body: #"{"detail":"nope"}"#)
        let model = model(transport: transport)
        model.step = .disclaimer

        await model.loadDisclaimer()

        XCTAssertTrue(model.disclaimerLoadFailed)
        XCTAssertNil(model.disclaimer)
        // Even if the flag were somehow set, there is no text to agree to.
        model.disclaimerAgreed = true
        XCTAssertFalse(model.canContinue, "no bundled copy on purpose; the step cannot be skipped")
    }
}

final class OnboardingAllergyTests: XCTestCase {
    @MainActor
    func testAllergiesAreOptionalAndTypedOnesAreAddedOnce() async {
        let session = AuthSession.make(baseURL: URL(string: "https://api.example")!, tokenStore: InMemoryTokenStore(),
                                       transport: StubTransport(status: 200, body: "{}"))
        let model = OnboardingViewModel(env: AppEnvironment(session: session))
        model.step = .allergies
        XCTAssertTrue(model.canContinue, "no allergies is a valid answer")

        model.toggleAllergy("peanut")
        model.customAllergy = "  Kiwi "
        model.addCustomAllergy()
        model.customAllergy = "kiwi"
        model.addCustomAllergy()
        XCTAssertEqual(model.allergies, ["peanut", "kiwi"])

        model.toggleAllergy("peanut")
        XCTAssertEqual(model.allergies, ["kiwi"])

        // Text typed but not yet added is kept when moving on
        model.customAllergy = "Mango"
        await model.next()
        XCTAssertEqual(model.allergies, ["kiwi", "mango"])
        XCTAssertEqual(model.step, .sharing)
    }
}

final class GreetingTests: XCTestCase {
    func testGreetingFollowsTheTimeOfDay() {
        let math = DateMath(timeZone: TimeZone(identifier: "UTC")!)
        func at(_ hour: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(hour * 3600)) }

        XCTAssertEqual(Formatting.greeting(at: at(8), name: "Taylor", math: math), "Good morning, Taylor")
        XCTAssertEqual(Formatting.greeting(at: at(14), name: "Taylor", math: math), "Good afternoon, Taylor")
        XCTAssertEqual(Formatting.greeting(at: at(21), name: "Taylor", math: math), "Good night, Taylor")
        XCTAssertEqual(Formatting.greeting(at: at(2), name: nil, math: math), "Good night")
        XCTAssertEqual(Formatting.greeting(at: at(8), name: "  ", math: math), "Good morning")
    }
}

final class QuickLogCatalogTests: XCTestCase {
    private func custom(_ name: String, key: String) throws -> CustomSymptom {
        try JSONCoding.decoder.decode(CustomSymptom.self, from: Data(#"{"id":1,"key":"\#(key)","name":"\#(name)","emoji":"🩺","bodyRegion":null}"#.utf8))
    }

    func testAServerWithoutSpecificsFallsBackToTheBuiltInList() throws {
        let oldServer = [SymptomCatalogItem(key: "nausea", name: "Nausea", emoji: "🤢", bodyRegion: "Stomach")]
        let grid = QuickLogViewModel.gridCatalog(serverDefaults: oldServer, custom: [try custom("Night Sweats", key: "custom:night-sweats")])
        XCTAssertEqual(grid.count, SymptomCatalogDefaults.items.count + 1)
        XCTAssertEqual(grid.first { $0.key == "nausea" }?.subtypes.map(\.name).contains("Vomiting"), true)
        XCTAssertEqual(grid.last?.name, "Night Sweats")
    }

    func testAServerWithSpecificsIsUsedAsSent() throws {
        let sub = SymptomCatalogItem(key: "nausea.vomiting", name: "Vomiting", emoji: "🤮", bodyRegion: "Stomach")
        let server = [SymptomCatalogItem(key: "nausea", name: "Nausea", emoji: "🤢", bodyRegion: "Stomach", subtypes: [sub])]
        let grid = QuickLogViewModel.gridCatalog(serverDefaults: server, custom: [try custom("vomiting", key: "custom:vomiting")])
        XCTAssertEqual(grid.map(\.key), ["nausea"], "a custom symptom that matches a built-in specific is hidden")
    }
}
