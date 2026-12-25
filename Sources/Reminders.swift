import Foundation

struct CareReminders {
    enum Kind:String {case water, tea, rest
        var line:String {
            switch self {
            case .water:return ["Water break. A few sips before the next cut.","Your water bottle's been suspiciously quiet. Take a sip.","Quick pause. Grab some water."].randomElement()!
            case .tea:return ["Chai break. The timeline can survive five minutes without you.","Feels like a good time for tea. Leave the screen here.","Tea time. Go put the kettle on."].randomElement()!
            case .rest:return ["Save your work and stretch your legs for a minute.","Look away from the screen for a bit. Give those eyes a break.","Drop your shoulders. Take a breath. The edit can wait a minute."].randomElement()!
            }
        }
    }
    let prefs:UserDefaults
    var enabled:Bool {prefs.object(forKey:"care.enabled") as? Bool ?? true}
    func setEnabled(_ on:Bool){prefs.set(on,forKey:"care.enabled")}
    func snooze(_ now:Date){prefs.set(now.addingTimeInterval(1800),forKey:"care.snooze")}
    func date(_ key:String)->Date {prefs.object(forKey:"care."+key) as? Date ?? .distantPast}
    func plan(_ now:Date){
        prefs.set(now.addingTimeInterval(Double(Int.random(in:35...55))*60),forKey:"care.next")
    }
    func due(_ now:Date,idle:Double,busy:Bool)->Kind? {
        guard enabled else {return nil}
        let cal=Calendar.current
        let hour=cal.component(.hour,from:now)
        guard (8..<22).contains(hour),idle<240,!busy,now>=date("snooze") else {return nil}
        let next=date("next")
        if next == .distantPast {plan(now);return nil}
        guard now>=next else {return nil}
        if (15..<18).contains(hour),!cal.isDate(date("tea"),inSameDayAs:now) {return .tea}
        return date("water")<=date("rest") ? .water : .rest
    }
    func record(_ kind:Kind,at now:Date){
        prefs.set(now,forKey:"care."+kind.rawValue)
        plan(now)
    }
}
