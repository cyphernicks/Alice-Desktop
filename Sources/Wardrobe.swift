import Foundation

/// Clock-driven personality cues, not a claim of human emotions.
enum AliceMood: String, CaseIterable {
    case mellow, focused, playful, relaxed, sleepy
    var title:String {rawValue.capitalized}
    static func scheduled(on date:Date = Date(), calendar:Calendar = .autoupdatingCurrent)->Self {
        switch calendar.component(.hour,from:date) {
        case 5..<9:return .mellow
        case 9..<15:return .focused
        case 15..<18:return .playful
        case 18..<22:return .relaxed
        default:return .sleepy
        }
    }
    var direction:String {
        switch self {
        case .mellow:return "Morning: understated, gentle, a little dry; ease into conversation."
        case .focused:return "Daytime: alert, crisp, curious, practical."
        case .playful:return "Late afternoon: a little more playful if the moment suits, never mean."
        case .relaxed:return "Evening: relaxed, conversational, quietly warm."
        case .sleepy:return "Late night: calm, concise and low-key; no unsolicited interruptions."
        }
    }
    var greeting:String {
        switch self {
        case .mellow:return "Morning. Easy start. No need to conquer the universe before tea."
        case .focused:return "Hey. Ready when you are."
        case .playful:return "Hey. Still on speaking terms with your timeline?"
        case .relaxed:return "Evening. Time to take it a little easier."
        case .sleepy:return "Hey. Keeping it quiet tonight."
        }
    }
    var response:String {
        switch self {
        case .mellow:return "Taking it easy this morning."
        case .focused:return "Focused. For once, no distractions."
        case .playful:return "In a teasing mood. You've been warned."
        case .relaxed:return "Relaxed. We can take our time."
        case .sleepy:return "Keeping things quiet. It's late."
        }
    }
    var motionRate:Double {
        switch self {case .mellow:return 0.85;case .focused:return 1;case .playful:return 1.13;case .relaxed:return 0.8;case .sleepy:return 0.65}
    }
    var motionAmount:Double {
        switch self {case .mellow:return 0.85;case .focused:return 1;case .playful:return 1.0;case .relaxed:return 0.8;case .sleepy:return 0.65}
    }
}

enum AliceOutfit: String, CaseIterable, Identifiable {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday
    case morning, evening, night, active
    static let weekdays:[Self] = [.monday,.tuesday,.wednesday,.thursday,.friday,.saturday,.sunday]
    var id: String { rawValue }
    var day: String { rawValue.capitalized }
    var name: String {
        switch self {
        case .monday: return "Cream & checks"
        case .tuesday: return "Camel overcoat"
        case .wednesday: return "Burgundy knit"
        case .thursday: return "Olive & pleats"
        case .friday: return "Navy tailoring"
        case .saturday: return "Rust casual"
        case .sunday: return "Lavender lounge"
        case .morning: return "Ivory morning knit"
        case .evening: return "Cream blouse & denim"
        case .night: return "Navy sleepwear"
        case .active: return "Forest green athleisure"
        }
    }
    // Apple's weekday component is Sunday=1, Monday=2, ... Saturday=7.
    static func scheduled(on date: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> Self {
        let weekday = calendar.component(.weekday, from: date)
        return weekdays[(weekday + 5) % 7]
    }
    static func automatic(on date:Date = Date(),calendar:Calendar = .autoupdatingCurrent)->Self {
        let hour=calendar.component(.hour,from:date)
        let day=scheduled(on:date,calendar:calendar)
        switch hour {
        case 0..<5,22..<24:return .night
        case 5..<9:return .morning
        case 9..<11 where day == .saturday || day == .sunday:return .active
        case 18..<22:return .evening
        default:return day
        }
    }
    var filename: String { rawValue + ".png" }
}

enum OutfitRequest:Equatable {
    case automatic, wear(AliceOutfit), current
    static func parse(_ text:String)->Self? {
        let w=CommandWords.normalize(text)
        if ["what are you wearing","what outfit are you wearing","what s your outfit"].contains(w) {return .current}
        if ["automatic outfits","automatic outfit","auto outfit","wear your scheduled outfit","reset outfit","choose your own outfit"].contains(w) {return .automatic}
        guard let prefix=["wear ","put on your ","change into ","change outfit to ","change your outfit to "].first(where:w.hasPrefix) else{return nil}
        let name=String(w.dropFirst(prefix.count)).replacingOccurrences(of:#"^(?:the|your) | outfit$"#,with:"",options:.regularExpression)
        if let outfit=AliceOutfit(rawValue:name){return .wear(outfit)}
        switch name {
        case "pajamas","pyjamas","sleepwear","nightwear":return .wear(.night)
        case "sportswear","gym clothes","athleisure","something sporty":return .wear(.active)
        case "evening clothes","something casual","casual clothes":return .wear(.evening)
        case "morning clothes","cardigan":return .wear(.morning)
        default:return nil
        }
    }
}
