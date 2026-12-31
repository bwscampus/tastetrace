import Foundation

/// `POST /api/foods/barcode`
///
/// A packaged food's printed name and ingredients. A miss is `found == false`
/// with a `message` to show rather than an error; `message` can also accompany
/// a hit, when the ingredient list is missing or was cut short.
public struct BarcodeProduct: Codable, Equatable, Sendable {
    public let found: Bool
    public let name: String
    public let ingredients: [IngredientDetail]
    public let containsGluten: Bool
    public let containsDairy: Bool
    public let containsGrains: Bool
    public let containsSugar: Bool
    public let containsNuts: Bool
    /// "open_food_facts" or "usda".
    public let source: String?
    public let message: String?

    public init(
        found: Bool,
        name: String = "",
        ingredients: [IngredientDetail] = [],
        containsGluten: Bool = false,
        containsDairy: Bool = false,
        containsGrains: Bool = false,
        containsSugar: Bool = false,
        containsNuts: Bool = false,
        source: String? = nil,
        message: String? = nil
    ) {
        self.found = found
        self.name = name
        self.ingredients = ingredients
        self.containsGluten = containsGluten
        self.containsDairy = containsDairy
        self.containsGrains = containsGrains
        self.containsSugar = containsSugar
        self.containsNuts = containsNuts
        self.source = source
        self.message = message
    }

    /// Open Food Facts' licence asks for credit wherever its data is shown.
    public var sourceName: String? {
        switch source {
        case "open_food_facts": return "Open Food Facts"
        case "usda": return "USDA FoodData Central"
        default: return nil
        }
    }
}

public extension APIClient {
    /// `barcode` is the digits under the bars; the server checks them.
    func lookUpBarcode(_ barcode: String) async throws -> BarcodeProduct {
        struct Body: Encodable { let barcode: String }
        return try await request(.post, "/api/foods/barcode", body: Body(barcode: barcode))
    }
}
