import Foundation

enum Flow {
    static func delay(_ text:String)->Int {
        let w=Awareness.words(text)
        let last=String(w.split(separator:" ").last ?? "")
        if ["stop","wait","pause","next","resume","previous","skip"].contains(w) {return 300}
        if ["because","and","if","but","so","um","uh","the","to","like","or","then","my","a","an","about","for","with","play","open","is","i","by","from","at","of"].contains(last) || text.hasSuffix(",") {return 1750}
        if text.hasSuffix("?") || MacAction.parse(text) != nil {return 680}
        return 850
    }
    static func incomplete(_ text:String)->Bool {
        let w=Awareness.words(text)
        guard !w.isEmpty else {return false}
        if ["play","open","launch","send","search","look up","set volume","turn on","turn off","read","check"].contains(w) {return true}
        if w.hasPrefix("play ") || w.hasPrefix("put on ") {
            return ["by","from","called","named"].contains(String(w.split(separator:" ").last ?? ""))
        }
        return false
    }
    static func interrupt(_ text:String,reply:String,allowCorrection:Bool=false)->Bool {
        let w=SpeechGate.words(text)
        let spoken=SpeechGate.words(reply)
        guard !w.isEmpty,!(" "+spoken+" ").contains(" "+w+" ") else {return false}
        if w.hasPrefix("alice ") || w.hasPrefix("hey alice ") {return true}
        if allowCorrection && ["no i meant ","actually i meant ","wait i meant ","no wait ","hold on ","let me finish"].contains(where:w.hasPrefix) {return true}
        if SpeechGate.addressed(text) {return !(" "+SpeechGate.words(reply)+" ").contains(" "+w+" ")}
        if let command=SessionCommand.parse(text),command == .stopListening {return !(" "+SpeechGate.words(reply)+" ").contains(" "+w+" ")}
        guard SessionCommand.parse(text) == .stopSpeaking || (MacAction.parse(text) == .player(.pause) && w != "pause") else {return false}
        return !(" "+SpeechGate.words(reply)+" ").contains(" "+w+" ")
    }
    static func parts(_ text:String)->[String] {
        guard text.count>85 else {return [text]}
        let ns=text as NSString
        let range=ns.range(of:#"[.!?]\s+"#,options:.regularExpression,range:NSRange(location:22,length:ns.length-22))
        guard range.location != NSNotFound,ns.length-NSMaxRange(range)>12 else {return [text]}
        return [ns.substring(to:range.location+1),ns.substring(from:NSMaxRange(range))]
    }
}

// Speech-level audio without any recognition result is different from a dead mic.
// 150 ms watchdog ticks; require repeated speech-like peaks, not a single transient.
struct RecognitionWatchdog {
    private var loudTicks=0
    mutating func observe(peak:Float,secondsSinceTranscript:Double)->Bool {
        if secondsSinceTranscript<5 {loudTicks=0;return false}
        loudTicks=max(0,min(40,loudTicks+(peak>0.035 ? 2:-1)))
        if loudTicks>=18 {loudTicks=0;return true}
        return false
    }
}

// Independent audio endpoint detection. Used when streaming dictation does not
// emit partial text: explicitly finish the request after real speech and silence.
struct AudioEndpoint {
    private(set) var speechTicks=0
    private(set) var quietTicks=0
    var hasSpeech:Bool {speechTicks>=3}
    mutating func observe(peak:Float)->Bool {
        if peak>=0.018 {
            speechTicks=min(100,speechTicks+1)
            quietTicks=0
        } else {
            quietTicks+=1
            if quietTicks>=5 {
                let done=hasSpeech
                self=Self()
                return done
            }
        }
        return false
    }
}

// Normalize polite framing, corrections and trailing address, without erasing
// negation ("don't open") or turning a question into an action.
enum CommandWords {
    static func normalize(_ text:String)->String {
        Awareness.words(text)
            .replacingOccurrences(of:#"^(?:(?:so|okay|ok|well|no|actually|hey) )+"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"^(?:(?:can|could|would) you )?(?:please )|^(?:can|could|would) you "#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"(?: (?:please|alice))+$"#,with:"",options:.regularExpression)
    }
}
