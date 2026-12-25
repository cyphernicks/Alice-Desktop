import Foundation

// The reading grace period starts only after recognition, generation and playback finish.
enum BubbleTiming {
    static func seconds(_ text:String)->Double {
        let words=text.split(whereSeparator: \.isWhitespace).count
        return min(18,max(3.5,Double(words)*0.30+1.5))
    }
}

enum SessionCommand:Equatable {
    case stopListening, stopSpeaking
    static func parse(_ text:String)->Self? {
        switch Awareness.words(text).replacingOccurrences(of:" alice$",with:"",options:.regularExpression) {
        case "stop listening","stop all","stop everything","go to sleep","end voice","turn off microphone":return .stopListening
        case "hold on","hang on","one second","stop talking","let me finish","no wait","stop","wait":return .stopSpeaking
        default:return nil
        }
    }
}
