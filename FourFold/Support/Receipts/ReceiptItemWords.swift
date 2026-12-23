import Foundation

/// Words that tell what an item on a receipt is. Add your own when something is not recognised.
extension ReceiptTopic {
    /// Written as `ReceiptParser.plain`. Words of up to four letters must stand alone ("ol" is beer, but not in
    /// "olje"); longer ones can be part of a word ("kattemat" in "KATTEMAT LAKS").
    private var itemWords: [String] {
        switch self {
        case .cleaning:
            return ["vaskemiddel", "toyvask", "skyllemiddel", "oppvask", "zalo", "omo", "blenda", "milo", "jif", "klorin", "ajax",
                    "gronnsape", "rengjoring", "toalettpapir", "toalettrens", "dopapir", "torkepapir", "torkerull",
                    "husholdningspapir", "kjokkenrull", "lambi", "serviett", "soppelpose", "avfallspose", "bosspose", "fryspose",
                    "brodpose", "matpapir", "bakepapir", "aluminiumsfolie", "plastfolie", "gladpack", "vaskeklut", "mikrofiber",
                    "lyspaere", "batteri", "stearinlys", "telys", "fyrstikker"]
        case .care:
            return ["tannkrem", "tannborste", "tanntrad", "munnskyll", "colgate", "solidox", "zendium", "sensodyne", "sjampo",
                    "shampoo", "balsam", "dusjsape", "dusjkrem", "dusjgele", "handsape", "flytende sape", "deodorant", "deo",
                    "barberhovel", "barberblad", "barberskum", "gillette", "bind", "libresse", "always", "tampong", "tampax",
                    "bomullspads", "q-tips", "ansiktskrem", "fuktighetskrem", "hudkrem", "handkrem", "bodylotion", "solkrem",
                    "harspray", "harvoks", "leppepomade", "mascara", "neglelakk", "nivea", "lano", "dove"]
        case .health:
            return ["paracet", "ibux", "ibuprofen", "nesespray", "plaster", "vitamin", "omega-3", "tran", "strepsils",
                    "hostesaft", "termometer", "voltaren", "allergi"]
        case .baby:
            return ["bleier", "bleie", "pampers", "libero", "barnemat", "babymat", "morsmelkerstatning", "vatservietter", "babygrot"]
        case .pets:
            return ["hundemat", "kattemat", "kattesand", "hundesnacks", "tyggebein", "whiskas", "pedigree", "frolic", "latz", "mjau"]
        case .alcohol:
            return ["rodvin", "hvitvin", "rosevin", "vin", "musserende", "prosecco", "champagne", "ol", "pils", "ipa", "cider",
                    "hansa", "ringnes", "tuborg", "carlsberg", "corona", "heineken", "frydenlund", "aass", "mack", "akevitt",
                    "vodka", "whisky", "cognac", "gin", "likor"]
        case .snacks:
            return ["sjokolade", "freia", "kvikk lunsj", "smash", "stratos", "daim", "snickers", "twix", "bounty", "marabou",
                    "toblerone", "kinder", "nidar", "potetgull", "chips", "popcorn", "ostepop", "maarud", "kims", "haribo", "laban",
                    "seigmenn", "godteri", "smagodt", "tyggegummi", "lakris", "brus", "coca-cola", "coca cola", "cola", "pepsi",
                    "fanta", "sprite", "solo", "urge", "mozell", "red bull", "energidrikk", "vitamin well", "iskrem", "kroneis",
                    "hennig olsen", "diplom-is", "kjeks", "cookies"]
        case .tobacco:
            return ["snus", "sigarett", "tobakk", "marlboro", "lighter", "zyn", "epok", "skruf"]
        case .clothes:
            return ["sokker", "strompebukse", "t-skjorte", "truse", "boxer", "bukse", "genser", "jakke", "votter"]
        case .electronics:
            return ["ladekabel", "usb", "hodetelefon", "skjoteledning", "minnekort"]
        case .home:
            return ["tulipan", "orkide", "potteplante", "blomsterbukett", "bukett", "stekepanne", "kasserolle", "handkle", "sengetoy"]
        case .books:
            return ["bok", "pocketbok", "ukeblad", "magasin", "avis"]
        case .fuel:
            return ["blyfri", "diesel", "adblue", "spylervaeske"]
        case .groceries:
            return ["melk", "helmelk", "lettmelk", "brod", "grovbrod", "knekkebrod", "rundstykke", "ost", "norvegia", "jarlsberg",
                    "brunost", "egg", "smor", "margarin", "yoghurt", "skyr", "romme", "flote", "kylling", "kjottdeig", "karbonadedeig",
                    "bacon", "polse", "skinke", "salami", "laks", "torsk", "reker", "fisk", "pasta", "spaghetti", "ris", "mel", "sukker",
                    "salt", "pepper", "olje", "rapsolje", "solsikkeolje", "olivenolje", "kaffe", "te", "juice", "banan", "eple", "epler", "appelsin", "druer", "tomat", "agurk",
                    "salat", "paprika", "lok", "potet", "gulrot", "gulrotter", "brokkoli", "avokado", "sitron", "frukt", "pizza",
                    "grandiosa", "taco", "tortilla", "saus", "ketchup", "majones", "havregryn", "musli", "frokostblanding",
                    "syltetoy", "leverpostei"]
        case .eatingOut, .transport, .travel, .fun, .phone:
            return []
        }
    }

    /// Food and drink that has one of the other words in its name.
    private static let foodAfterAll = ["balsamico", "alkoholfri", "alkofri", "uten alkohol", "cidereddik", "vineddik",
                                       "rodvinseddik", "hvitvinseddik", "rodvinssaus", "hvitvinssaus", "kokesjokolade"]

    /// What an item is, judged from its name (which must be `ReceiptParser.plain`). The longest word decides:
    /// "potetgull" is a snack although "potet" is not. Food comes last, since it is also a scent ("Zalo sitron").
    static func item(named name: String) -> ReceiptTopic? {
        if foodAfterAll.contains(where: name.contains) { return .groceries }
        func longestWord(of topic: ReceiptTopic) -> Int {
            topic.itemWords.filter { $0.count <= 4 ? ReceiptParser.contains($0, in: name) : name.contains($0) }
                .map(\.count).max() ?? 0
        }
        let best = allCases.filter { $0 != .groceries }
            .map { (topic: $0, length: longestWord(of: $0)) }
            .max { $0.length < $1.length }
        if let best, best.length > 0 { return best.topic }
        return longestWord(of: .groceries) > 0 ? .groceries : nil
    }

    /// Shops where everything on the receipt belongs together, so its items are not sorted one by one.
    var isOneKindOfThing: Bool {
        switch self {
        case .eatingOut, .transport, .travel, .fun, .phone: return true
        default: return false
        }
    }
}
