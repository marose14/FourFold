import Foundation

/// What a shop sells or what an item is, used to find a category for it.
enum ReceiptTopic: CaseIterable {
    case groceries, eatingOut, fuel, transport, health, clothes, electronics, home, alcohol, travel, fun, books, phone, pets
    /// Only for items (see `ReceiptItemWords.swift`): what a supermarket sells besides food.
    case cleaning, care, snacks, tobacco, baby

    /// Words to look for in your category names, the best match first (written as `ReceiptParser.plain`).
    var categoryWords: [String] {
        switch self {
        case .groceries: return ["groceries", "grocery", "dagligvarer", "matvarer", "supermarket", "mat", "food"]
        case .eatingOut: return ["eating out", "restaurant", "restaurants", "restauranter", "spise ute", "uteliv", "cafe",
                                 "kafe", "takeaway", "dining", "food", "mat"]
        case .fuel: return ["fuel", "drivstoff", "bensin", "petrol", "gas", "car", "bil", "transport"]
        case .transport: return ["transport", "transportation", "public transport", "kollektivt", "kollektiv", "reise til jobb", "car", "bil"]
        case .health: return ["health", "helse", "pharmacy", "apotek", "medicine", "medisin", "doctor", "lege"]
        case .clothes: return ["clothes", "clothing", "klaer", "sko", "shopping"]
        case .electronics: return ["electronics", "elektronikk", "shopping"]
        case .home: return ["home", "hjem", "interior", "interior design", "furniture", "mobler", "household", "husholdning",
                            "maintenance", "vedlikehold", "oppussing", "shopping"]
        case .alcohol: return ["alcohol", "alkohol", "wine", "vin", "vinmonopolet", "drinks", "groceries", "dagligvarer", "food", "mat"]
        case .travel: return ["travel", "reise", "reiser", "vacation", "holiday", "ferie"]
        case .fun: return ["fun", "hobbies", "hobby", "hobbyer", "entertainment", "underholdning", "leisure", "fritid"]
        case .books: return ["books", "boker", "fun", "hobbies", "fritid", "shopping"]
        case .phone: return ["phone", "mobile", "mobil", "telefon", "subscriptions", "abonnement", "abonnementer"]
        case .pets: return ["pets", "pet", "kjaeledyr", "dyr", "dog", "hund", "cat", "katt"]
        case .cleaning: return ["household", "husholdning", "husholdningsartikler", "cleaning", "rengjoring", "renhold",
                                "vask", "other groceries", "andre dagligvarer", "home", "hjem"]
        case .care: return ["personal care", "personlig pleie", "hygiene", "toiletries", "toalettsaker", "beauty", "skjonnhet",
                            "cosmetics", "kosmetikk", "sminke", "velvaere", "pleie", "household", "husholdning",
                            "other groceries", "andre dagligvarer"]
        case .snacks: return ["snacks", "snack", "sweets", "candy", "godteri", "godis", "treats", "soda", "brus", "kos"]
        case .tobacco: return ["tobacco", "tobakk", "snus", "smoking", "royk", "other groceries", "andre dagligvarer"]
        case .baby: return ["baby", "children", "child", "kids", "kid", "barn", "barna", "other groceries", "andre dagligvarer"]
        }
    }

    /// Category icons that mean the same, for categories with other names.
    var symbols: [String] {
        switch self {
        case .groceries: return ["cart.fill"]
        case .eatingOut: return ["fork.knife", "cup.and.saucer.fill"]
        case .fuel: return ["fuelpump.fill", "car.fill"]
        case .transport: return ["bus.fill", "car.fill"]
        case .health: return ["cross.case.fill", "pills.fill"]
        case .clothes: return ["tshirt.fill", "bag.fill"]
        case .electronics: return ["bag.fill"]
        case .home: return ["wrench.and.screwdriver.fill", "bag.fill"]
        case .alcohol: return []
        case .travel: return ["airplane", "bed.double.fill"]
        case .fun: return ["film.fill", "gamecontroller.fill", "figure.run", "music.note"]
        case .books: return ["book.fill"]
        case .phone: return ["iphone", "wifi"]
        case .pets: return ["pawprint.fill"]
        case .cleaning, .care, .snacks, .tobacco, .baby: return []
        }
    }

    /// Words that tell what kind of place it is, when the shop itself is not a known one.
    fileprivate var placeWords: [String] {
        switch self {
        case .groceries: return ["supermarked", "supermarket", "dagligvare", "matbutikk", "grocery", "kolonial"]
        case .eatingOut: return ["restaurant", "ristorante", "cafe", "kafe", "kaffebar", "kaffe", "coffee", "pizzeria", "pizza",
                                 "sushi", "burger", "kebab", "bakeri", "bakery", "bistro", "grill", "gatekjokken", "pub", "bar"]
        case .fuel: return ["bensin", "bensinstasjon", "diesel", "drivstoff", "petrol"]
        case .transport: return ["taxi", "parkering", "parking", "buss", "kollektivtrafikk", "bompenger", "ferge"]
        case .health: return ["apotek", "pharmacy", "legesenter", "lege", "legekontor", "legevakt", "tannlege", "tannklinikk",
                              "fysioterapi", "optiker"]
        case .clothes: return ["klaer", "sko", "fashion", "clothing"]
        case .electronics: return ["elektronikk", "electronics"]
        case .home: return ["mobler", "byggevarer", "jernvare", "interior", "hagesenter", "blomster"]
        case .alcohol: return ["vinmonopol"]
        case .travel: return ["hotel", "hotell", "hostel", "airlines", "flyreise"]
        case .fun: return ["kino", "cinema", "museum", "teater", "treningssenter", "svommehall", "bowling"]
        case .books: return ["bokhandel", "bookstore", "bookshop"]
        case .phone: return ["mobilabonnement"]
        case .pets: return ["dyrebutikk", "dyreklinikk", "veterinaer", "zoo"]
        case .cleaning, .care, .snacks, .tobacco, .baby: return []
        }
    }

    /// The kind of place, judged from the shop's name and the first lines of the receipt.
    static func place(in text: String) -> ReceiptTopic? {
        allCases.first { topic in topic.placeWords.contains { ReceiptParser.contains($0, in: text) } }
    }
}

/// A shop chain that is recognised by name. Add your own favourites to `all`.
struct ReceiptShop {
    /// The name as it is saved on the transaction.
    let name: String
    let topic: ReceiptTopic
    /// How it is written on receipts (as `ReceiptParser.plain`), when that is not simply the name.
    var spellings: [String] = []

    /// Longer names come before shorter ones they contain ("Coop Obs Bygg" before "Coop Obs").
    static let all: [ReceiptShop] = [
        ReceiptShop(name: "Rema 1000", topic: .groceries, spellings: ["rema 1000", "rema1000", "rema"]),
        ReceiptShop(name: "Kiwi", topic: .groceries),
        ReceiptShop(name: "Meny", topic: .groceries),
        ReceiptShop(name: "Coop Obs Bygg", topic: .home, spellings: ["obs bygg", "coop byggmix"]),
        ReceiptShop(name: "Coop Obs", topic: .groceries, spellings: ["coop obs", "obs hypermarked"]),
        ReceiptShop(name: "Coop Extra", topic: .groceries, spellings: ["coop extra", "extra"]),
        ReceiptShop(name: "Coop Prix", topic: .groceries, spellings: ["coop prix"]),
        ReceiptShop(name: "Coop Mega", topic: .groceries, spellings: ["coop mega"]),
        ReceiptShop(name: "Coop", topic: .groceries),
        ReceiptShop(name: "Joker", topic: .groceries),
        ReceiptShop(name: "Spar", topic: .groceries, spellings: ["spar", "eurospar"]),
        ReceiptShop(name: "Bunnpris", topic: .groceries),
        ReceiptShop(name: "Oda", topic: .groceries),
        ReceiptShop(name: "Narvesen", topic: .groceries),
        ReceiptShop(name: "7-Eleven", topic: .groceries, spellings: ["7-eleven", "7 eleven"]),
        ReceiptShop(name: "Normal", topic: .groceries),
        ReceiptShop(name: "Vinmonopolet", topic: .alcohol),
        ReceiptShop(name: "Espresso House", topic: .eatingOut),
        ReceiptShop(name: "Starbucks", topic: .eatingOut),
        ReceiptShop(name: "Kaffebrenneriet", topic: .eatingOut),
        ReceiptShop(name: "McDonald's", topic: .eatingOut, spellings: ["mcdonald's", "mcdonalds", "mcdonald’s"]),
        ReceiptShop(name: "Burger King", topic: .eatingOut),
        ReceiptShop(name: "Peppes Pizza", topic: .eatingOut, spellings: ["peppes"]),
        ReceiptShop(name: "Egon", topic: .eatingOut),
        ReceiptShop(name: "Foodora", topic: .eatingOut),
        ReceiptShop(name: "Wolt", topic: .eatingOut),
        ReceiptShop(name: "Circle K", topic: .fuel, spellings: ["circle k"]),
        ReceiptShop(name: "Esso", topic: .fuel),
        ReceiptShop(name: "Shell", topic: .fuel),
        ReceiptShop(name: "Uno-X", topic: .fuel, spellings: ["uno-x", "uno x"]),
        ReceiptShop(name: "YX", topic: .fuel),
        ReceiptShop(name: "St1", topic: .fuel),
        ReceiptShop(name: "Ruter", topic: .transport),
        ReceiptShop(name: "Vy", topic: .transport),
        ReceiptShop(name: "EasyPark", topic: .transport),
        ReceiptShop(name: "Apotek 1", topic: .health, spellings: ["apotek 1"]),
        ReceiptShop(name: "Vitusapotek", topic: .health),
        ReceiptShop(name: "Boots", topic: .health, spellings: ["boots apotek", "boots"]),
        ReceiptShop(name: "Specsavers", topic: .health),
        ReceiptShop(name: "H&M", topic: .clothes, spellings: ["h&m", "h & m", "hennes & mauritz"]),
        ReceiptShop(name: "Zara", topic: .clothes),
        ReceiptShop(name: "Cubus", topic: .clothes),
        ReceiptShop(name: "Dressmann", topic: .clothes),
        ReceiptShop(name: "Lindex", topic: .clothes),
        ReceiptShop(name: "KappAhl", topic: .clothes),
        ReceiptShop(name: "Bik Bok", topic: .clothes),
        ReceiptShop(name: "XXL", topic: .clothes),
        ReceiptShop(name: "Elkjøp", topic: .electronics),
        ReceiptShop(name: "Power", topic: .electronics),
        ReceiptShop(name: "Komplett", topic: .electronics),
        ReceiptShop(name: "IKEA", topic: .home),
        ReceiptShop(name: "Jula", topic: .home),
        ReceiptShop(name: "Biltema", topic: .home),
        ReceiptShop(name: "Clas Ohlson", topic: .home),
        ReceiptShop(name: "Jernia", topic: .home),
        ReceiptShop(name: "Jysk", topic: .home),
        ReceiptShop(name: "Kid Interiør", topic: .home),
        ReceiptShop(name: "Maxbo", topic: .home),
        ReceiptShop(name: "Byggmax", topic: .home),
        ReceiptShop(name: "Plantasjen", topic: .home),
        ReceiptShop(name: "Europris", topic: .home),
        ReceiptShop(name: "Norwegian", topic: .travel, spellings: ["norwegian air"]),
        ReceiptShop(name: "SAS", topic: .travel, spellings: ["scandinavian airlines"]),
        ReceiptShop(name: "Odeon", topic: .fun),
        ReceiptShop(name: "Sats", topic: .fun),
        ReceiptShop(name: "Ark", topic: .books, spellings: ["ark bokhandel"]),
        ReceiptShop(name: "Norli", topic: .books),
        ReceiptShop(name: "Musti", topic: .pets),
        ReceiptShop(name: "Buddy", topic: .pets, spellings: ["buddy dyrebutikk"])
    ]

    /// The chain whose name is in `text` (which must be `ReceiptParser.plain`).
    static func known(in text: String) -> ReceiptShop? {
        all.first { shop in
            let spellings = shop.spellings.isEmpty ? [ReceiptParser.plain(shop.name)] : shop.spellings
            return spellings.contains { ReceiptParser.contains($0, in: text) }
        }
    }
}
