import Foundation

// Small, continuous motion curves. Feet stay fixed; torso and face move independently.
struct AliceMotion {
    let breath:Double
    let sway:Double
    let nod:Double
    let blink:Double
    let mouth:Double
    static func smooth(_ x:Double)->Double {let v=max(0,min(1,x));return v*v*(3-2*v)}
    static func frame(_ time:Double,speech:Double,listening:Bool,reduced:Bool,mood:AliceMood = .focused)->Self {
        let rate=mood.motionRate, amount=mood.motionAmount
        let phase=(time*rate).truncatingRemainder(dividingBy:19.7)
        // Deliberately irregular spacing and symmetric eyelid easing.
        let blink=[2.15,6.8,11.2,11.65,17.4].map { center in
            let d=abs(phase-center)
            return smooth(1-d/0.15)
        }.max() ?? 0
        let strength=max(0,min(1,speech))
        return .init(breath:reduced ? 0:sin(time*1.65*rate)*1.7*amount,
                     sway:reduced ? 0:sin(time*0.74*rate)*2.7*amount,
                     nod:reduced ? 0:(listening ? sin(time*1.13*rate)*1.2*amount:sin(time*0.8*rate)*0.65*amount)+strength*1.8,
                     blink:reduced ? 0:blink,mouth:strength)
    }
}
