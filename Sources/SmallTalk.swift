import Foundation

// Short reliable reactions for common conversational openings. Everything else uses the local model.
enum SmallTalk {
    static func reply(_ text:String)->String? {
        let w=Awareness.questionWords(text)
        switch w {
        case "who are you","what are you","what s your name","what is your name","introduce yourself","tell me about yourself":
            return "Alice. Your local AI assistant, with slightly better judgment than you."
        case "how are you","how are you doing","how s it going":
            return "Running fine. No existential crisis scheduled."
        case "are you listening","can you hear me","do you hear me":
            return "Yep. Loud and clear."
        case "check yourself","check who you are","who check yourself":
            return "I'm Alice, your local Mac assistant."

        case "i am bored","i m bored","im bored","bored":
            return ["And yet somehow that timeline still exists.","Your brain needs a change of scenery.","Well, you've got my attention. Dangerous start."].randomElement()
        case "hey","hi","hello","hey alice","hello alice","hi alice","alice":
            return ["Hey. There you are.","Hey. I'm here.","Mm? I'm listening."].randomElement()
        case "ok","okay","all right","alright","cool","got it":return "Mm-hm."
        case "what s going on","what s going on alice","what are you doing","what s up":return "Here, keeping you company."
        case "can you laugh","laugh","laugh for me","can you laugh like ha ha ha":return "Ha ha. Satisfied?"
        case "thanks","thank you","thanks alice","thank you alice":
            return ["Obviously.","Anytime.","Don't mention it."].randomElement()
        default:return nil
        }
    }
}
