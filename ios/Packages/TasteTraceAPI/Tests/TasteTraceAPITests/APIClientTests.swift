import XCTest
@testable import TasteTraceAPI

final class APIClientTests: XCTestCase {
    var transport: MockTransport!
    var client: APIClient!

    override func setUp() {
        transport = MockTransport()
        client = APIClient(baseURL: URL(string: "https://api.example")!, transport: transport, tokenProvider: StaticTokenProvider("tt_test"))
    }

    func testDecodesDayEntriesWithBothTimestampForms() async throws {
        try transport.stub("GET", "/api/entries/date", fixture: "day")
        let day = try await client.entries(on: "2026-09-11", tz: "America/Los_Angeles")

        XCTAssertEqual(day.meals.count, 1)
        XCTAssertEqual(day.meals[0].ingredientNames, ["sourdough bread", "avocado", "salt"])
        XCTAssertEqual(day.meals[0].ingredientDetails?[0].cookMethod, "toasted")
        XCTAssertEqual(day.symptoms.count, 2)
        XCTAssertEqual(day.symptoms[0].resolvedIntensity, 3)
        XCTAssertEqual(day.symptoms[1].resolvedIntensity, 2, "Mild without intensity maps to 2")
        XCTAssertEqual(day.timeline.map(\.id), ["meal-12", "symptom-9", "symptom-10"])

        let url = transport.requests[0].url!
        XCTAssertTrue(url.query!.contains("date=2026-09-11"))
        XCTAssertTrue(url.query!.contains("tz=America/Los_Angeles"))
        XCTAssertEqual(transport.requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer tt_test")
    }

    func testSignInSendsAFormAndDecodesTheBearerToken() async throws {
        transport.stub("POST", "/api/auth/bearer/login", json: #"{"access_token":"abc123","token_type":"bearer"}"#)
        try transport.stub("GET", "/api/users/me", fixture: "user")

        let auth = try await client.signIn(email: "taylor@example.com", password: "a pass phrase")

        XCTAssertEqual(auth.token, "abc123")
        XCTAssertEqual(auth.user.shownName, "Taylor Josephson")

        // Sign-in is the one form-encoded call, per the OAuth2 password flow
        let login = transport.requests[0]
        XCTAssertEqual(login.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        let body = String(decoding: login.httpBody!, as: UTF8.self)
        XCTAssertTrue(body.contains("username=taylor%40example.com"), body)
        XCTAssertTrue(body.contains("password=a%20pass%20phrase"), body)

        // The token is then used to read the account
        XCTAssertEqual(transport.requests[1].value(forHTTPHeaderField: "Authorization"), "Bearer abc123")
    }

    func testMarkersAndCatalog() async throws {
        try transport.stub("GET", "/api/entries/markers", fixture: "markers")
        let markers = try await client.markers(from: Date(), to: Date(), tz: "UTC")
        XCTAssertEqual(markers["2026-09-11"]?.status, "symptom")
        XCTAssertNil(markers["2026-09-12"]?.status)

        try transport.stub("GET", "/api/symptom-catalog", fixture: "catalog")
        let catalog = try await client.symptomCatalog()
        XCTAssertEqual(catalog.all.map(\.key), ["acid_reflux", "custom:brain-fog"])
        XCTAssertEqual(catalog.defaults[0].subtypes, [], "an older server sends no specifics")
    }

    func testCatalogDecodesSpecifics() throws {
        let json = #"""
        {"defaults":[{"key":"nausea","name":"Nausea","emoji":"🤢","bodyRegion":"Stomach",
          "subtypes":[{"key":"nausea.vomiting","name":"Vomiting","emoji":"🤮","bodyRegion":"Stomach","subtypes":[]}]}],
         "custom":[]}
        """#
        let catalog = try JSONCoding.decoder.decode(SymptomCatalog.self, from: Data(json.utf8))
        XCTAssertEqual(catalog.defaults[0].subtypes.map(\.name), ["Vomiting"])
        XCTAssertEqual(catalog.defaults[0].subtypes[0].key, "nausea.vomiting")
    }

    func testCoverageDecodes() async throws {
        try transport.stub("GET", "/api/coverage", fixture: "coverage")
        let coverage = try await client.coverage(on: "2026-09-17", tz: "America/Los_Angeles")
        XCTAssertEqual(coverage.slots["Breakfast"]?.time, "08:15")
        XCTAssertEqual(coverage.slots["Dinner"]?.logged, false)
        XCTAssertEqual(coverage.fraction, 2.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(coverage.streak.days, 5)
        XCTAssertEqual(coverage.weekSlots.bySlot["Lunch"]?.logged, 3)
    }

    func testFoodOccurrencesSendsTheSearchAndDecodes() async throws {
        try transport.stub("GET", "/api/foods/occurrences", fixture: "foodOccurrences")
        let found = try await client.foodOccurrences("avocado", tz: "America/Los_Angeles")
        XCTAssertEqual(found.total, 2)
        XCTAssertEqual(found.occurrences.map(\.mealName), ["Avocado Sourdough Toast", "Guacamole"])
        XCTAssertEqual(found.occurrences[0].symptomsAfter.first?.name, "Acid Reflux")
        XCTAssertTrue(found.occurrences[1].symptomsAfter.isEmpty)
        XCTAssertTrue(transport.requests[0].url!.query!.contains("q=avocado"))
    }

    func testSymptomOccurrencesDecodes() async throws {
        transport.stub("GET", "/api/symptoms/occurrences", json: """
        {"query":"reflux","windowHours":24,"total":1,"withMeals":1,"occurrences":[{"symptomId":9,"name":"Acid Reflux",
         "severity":"Moderate","intensity":3,"at":"2026-09-17T21:29:00Z","date":"2026-09-17",
         "mealsBefore":[{"mealId":14,"mealName":"Avocado Sourdough Toast","at":"2026-09-17T19:45:00Z","onsetHours":1.7}]}]}
        """)
        let found = try await client.symptomOccurrences("reflux", tz: "America/Los_Angeles")
        XCTAssertEqual(found.occurrences.first?.intensity, 3)
        XCTAssertEqual(found.occurrences.first?.mealsBefore.first?.mealName, "Avocado Sourdough Toast")
    }

    func testErrorsMapToAPIError() async throws {
        transport.stub("GET", "/api/users/me", status: 401, json: "Unauthorized")
        do { _ = try await client.currentUser(); XCTFail("expected throw") }
        catch let error as APIError { XCTAssertEqual(error, .unauthorized) }

        transport.stub("POST", "/api/symptoms", status: 400, json: #"{"message":"Invalid symptom data"}"#)
        do {
            _ = try await client.createSymptom(.init(name: "x", intensity: 9, timestamp: Date(), tz: "UTC"))
            XCTFail("expected throw")
        } catch let error as APIError {
            XCTAssertEqual(error, .server(status: 400, message: "Invalid symptom data"))
        }
    }

    func testEncodesTimestampsAsISO8601() throws {
        let meal = NewMeal(name: "Tea", mealType: .snack, timestamp: Date(timeIntervalSince1970: 1_789_000_000), tz: "UTC")
        let json = String(data: try JSONCoding.encoder.encode(meal), encoding: .utf8)!
        XCTAssertTrue(json.contains(#""timestamp":"2026-09-10T"#), json)
        XCTAssertTrue(json.contains(#""mealType":"Snack""#))
    }

    func testGroupedTimelinePutsAMealsFoodsTogether() throws {
        func meal(_ id: Int, _ type: String, _ time: String) -> String {
            #"{"id":\#(id),"name":"Food \#(id)","mealType":"\#(type)","timestamp":"2026-09-11T\#(time):00Z","date":"2026-09-11"}"#
        }
        let json = #"{"date":"2026-09-11","meals":["# + [
            meal(1, "Dinner", "19:00"), meal(2, "Dinner", "19:00"), meal(3, "Dinner", "19:40"),
            meal(4, "Snack", "10:00"), meal(5, "Snack", "16:00"), meal(6, "Snack", "16:00"),
        ].joined(separator: ",") + #"],"symptoms":[{"id":9,"name":"Bloating","severity":"Mild","timestamp":"2026-09-11T20:00:00Z","date":"2026-09-11"}]}"#
        let day = try JSONCoding.decoder.decode(DayEntries.self, from: Data(json.utf8))

        XCTAssertEqual(day.groupedTimeline.map(\.id), ["meals-4", "meals-5", "meals-1", "symptom-9"])
        guard case .meals(let dinner) = day.groupedTimeline[2] else { return XCTFail("expected dinner") }
        XCTAssertEqual(dinner.meals.map(\.id), [1, 2, 3])
        guard case .meals(let snacks) = day.groupedTimeline[1] else { return XCTFail("expected snacks") }
        XCTAssertEqual(snacks.meals.map(\.id), [5, 6], "Snacks only group when logged together")
    }
}

final class AccountDeletionTests: XCTestCase {
    func testDeleteAccountSendsThePasswordToDeleteMe() async throws {
        let transport = MockTransport()
        let client = APIClient(baseURL: URL(string: "https://api.example")!, transport: transport, tokenProvider: StaticTokenProvider("tt_test"))
        transport.stub("DELETE", "/api/users/me", status: 204, json: "")

        try await client.deleteAccount(password: "a pass phrase")

        let request = transport.requests[0]
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.path, "/api/users/me")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tt_test")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: String]
        XCTAssertEqual(body?["password"], "a pass phrase")
    }
}

final class MealPhotoTests: XCTestCase {
    var transport: MockTransport!
    var client: APIClient!

    override func setUp() {
        transport = MockTransport()
        client = APIClient(baseURL: URL(string: "https://api.example")!, transport: transport, tokenProvider: StaticTokenProvider("tt_test"))
    }

    func testDecodesARecognitionIntoTheTypesTheEditorAlreadyUses() async throws {
        try transport.stub("POST", "/api/ai/meal-photo", fixture: "mealPhoto")
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0x00, 0x01])

        let read = try await client.recognizeMealPhoto(jpeg: jpeg, kind: .meal, mealType: .lunch, hint: "burrito")

        XCTAssertTrue(read.recognized)
        XCTAssertEqual(read.name, "Chicken burrito bowl")
        // The existing types, so this goes straight into IngredientEditor
        XCTAssertEqual(read.ingredients, [
            IngredientDetail(name: "chicken", cookMethod: "grilled"),
            IngredientDetail(name: "black beans", cookMethod: nil),
        ])
        XCTAssertEqual(read.mealCategory, .lunch)
        XCTAssertEqual(read.confidence, "high")
        XCTAssertEqual(read.model, "gpt-6-astra")
        XCTAssertNil(read.message)
        XCTAssertTrue(read.containsDairy && read.containsGrains)
    }

    func testSendsTheImageAsBase64WithTheKindAndHint() async throws {
        try transport.stub("POST", "/api/ai/meal-photo", fixture: "mealPhoto")
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0x0A, 0x0B, 0x0C])

        _ = try await client.recognizeMealPhoto(jpeg: jpeg, kind: .label, mealType: nil, hint: "  pasta  ")

        let request = transport.requests[0]
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tt_test")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any]
        XCTAssertEqual(body?["imageBase64"] as? String, jpeg.base64EncodedString())
        XCTAssertEqual(body?["kind"] as? String, "label")
        XCTAssertEqual(body?["hint"] as? String, "pasta", "the hint is trimmed before it is sent")
        XCTAssertNil(body?["mealType"] ?? nil)
    }

    func testAnEmptyHintIsOmittedRatherThanSentBlank() async throws {
        try transport.stub("POST", "/api/ai/meal-photo", fixture: "mealPhoto")
        _ = try await client.recognizeMealPhoto(jpeg: Data([0xFF, 0xD8, 0xFF]), hint: "   ")

        let body = try JSONSerialization.jsonObject(with: transport.requests[0].httpBody!) as? [String: Any]
        XCTAssertNil(body?["hint"] ?? nil)
    }

    func testAnUnreadablePhotoDecodesAsAMessageRatherThanAnError() async throws {
        transport.stub("POST", "/api/ai/meal-photo", json: #"""
        {"recognized":false,"name":"","ingredients":[],"mealCategory":null,
         "containsGluten":false,"containsDairy":false,"containsGrains":false,
         "containsSugar":false,"containsNuts":false,"confidence":"low",
         "kind":"meal","model":"gpt-6-astra",
         "message":"We couldn't read that photo. Type the meal in instead."}
        """#)

        let read = try await client.recognizeMealPhoto(jpeg: Data([0xFF, 0xD8, 0xFF]))

        XCTAssertFalse(read.recognized)
        XCTAssertTrue(read.ingredients.isEmpty)
        XCTAssertEqual(read.message, "We couldn't read that photo. Type the meal in instead.")
        XCTAssertFalse(read.containsDairy)
    }

    func testBeingSwitchedOffSurfacesTheServersMessage() async throws {
        transport.stub("POST", "/api/ai/meal-photo", status: 503, json: #"{"detail":"Photo recognition isn't available right now. Type the meal in instead."}"#)

        do {
            _ = try await client.recognizeMealPhoto(jpeg: Data([0xFF, 0xD8, 0xFF]))
            XCTFail("a 503 should throw so the view model can show the message")
        } catch let error as APIError {
            guard case .server(let status, let message) = error else {
                return XCTFail("expected a server error, got \(error)")
            }
            XCTAssertEqual(status, 503)
            XCTAssertEqual(
                message,
                "Photo recognition isn't available right now. Type the meal in instead.",
                "FastAPI puts the text in `detail`; dropping it leaves only \"Request failed\""
            )
        }
    }
}

final class ServerErrorMessageTests: XCTestCase {
    private func error(status: Int, json: String) async -> APIError? {
        let transport = MockTransport()
        let client = APIClient(baseURL: URL(string: "https://api.example")!, transport: transport, tokenProvider: StaticTokenProvider("tt_test"))
        transport.stub("GET", "/api/coverage", status: status, json: json)
        do {
            _ = try await client.coverage(on: "2026-09-11", tz: "America/Los_Angeles")
            return nil
        } catch let error as APIError {
            return error
        } catch {
            return nil
        }
    }

    func testFastAPIDetailReachesTheScreen() async throws {
        let error = await self.error(status: 429, json: #"{"detail":"Give it a few seconds."}"#)
        XCTAssertEqual(error?.message, "Give it a few seconds.")
    }

    func testTheOlderMessageKeyStillWorks() async throws {
        let error = await self.error(status: 400, json: #"{"message":"Something specific."}"#)
        XCTAssertEqual(error?.message, "Something specific.")
    }

    func testAValidationErrorFallsBackRatherThanShowingFieldNoise() async throws {
        // FastAPI makes `detail` an array here, with nothing worth showing.
        let body = #"{"detail":[{"loc":["body","imageBase64"],"msg":"too long","type":"string_too_long"}]}"#
        let error = await self.error(status: 422, json: body)
        XCTAssertEqual(error?.message, "Request failed (422).")
    }
}

final class BarcodeTests: XCTestCase {
    var transport: MockTransport!
    var client: APIClient!

    override func setUp() {
        transport = MockTransport()
        client = APIClient(baseURL: URL(string: "https://api.example")!, transport: transport, tokenProvider: StaticTokenProvider("tt_test"))
    }

    func testSendsTheNumberInTheBodyAndDecodesTheProduct() async throws {
        transport.stub("POST", "/api/foods/barcode", json: #"""
        {"found":true,"name":"Cheetos Crunchy",
         "ingredients":[{"name":"corn meal","cookMethod":null},{"name":"whey","cookMethod":null}],
         "containsGluten":false,"containsDairy":true,"containsGrains":true,
         "containsSugar":false,"containsNuts":false,"source":"open_food_facts","message":null}
        """#)

        let product = try await client.lookUpBarcode("0028400589864")

        XCTAssertEqual(product.name, "Cheetos Crunchy")
        XCTAssertEqual(product.ingredients, [IngredientDetail(name: "corn meal"), IngredientDetail(name: "whey")])
        XCTAssertTrue(product.containsDairy)
        XCTAssertEqual(product.sourceName, "Open Food Facts")
        let request = transport.requests[0]
        XCTAssertEqual(request.url?.path, "/api/foods/barcode", "the number stays out of the URL, and so out of logs")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any]
        XCTAssertEqual(body?["barcode"] as? String, "0028400589864")
    }

    func testAMissIsAMessageRatherThanAnError() async throws {
        transport.stub("POST", "/api/foods/barcode", json: #"""
        {"found":false,"name":"","ingredients":[],"containsGluten":false,"containsDairy":false,
         "containsGrains":false,"containsSugar":false,"containsNuts":false,"source":null,
         "message":"We couldn't find that barcode. Type the food in instead."}
        """#)
        let product = try await client.lookUpBarcode("0000000000017")
        XCTAssertFalse(product.found)
        XCTAssertNil(product.sourceName)
        XCTAssertNotNil(product.message)
    }
}
