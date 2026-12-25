import AppKit
import ApplicationServices

enum MusicPlayer:String {
    case next="Next", previous="Previous", pause="Pause", resume="Play"

    static func parse(_ words:String)->Self? {
        let w=words.replacingOccurrences(of:"^(please |can you |could you )| please$",with:"",options:.regularExpression)
        switch w {
        case "next","next song","next track","skip","skip it","skip song","skip this song","play next","play the next song","play next song","change the song","change song":return .next
        case "previous","previous song","previous track","last song","go back a song","play previous song":return .previous
        case "pause","pause it","pause music","pause the music","pause the song","stop music","stop the music":return .pause
        case "resume","resume music","resume the music","resume playback","play it","unpause","unpause music":return .resume
        default:return nil
        }
    }

    static func automationAllowed()->Bool {
        let address=NSAppleEventDescriptor(bundleIdentifier:"com.brave.Browser")
        return AEDeterminePermissionToAutomateTarget(address.aeDesc,typeWildCard,typeWildCard,false)==noErr
    }
    static func requestBraveAutomation() -> OSStatus {
        let address=NSAppleEventDescriptor(bundleIdentifier:"com.brave.Browser")
        return AEDeterminePermissionToAutomateTarget(address.aeDesc, typeWildCard, typeWildCard, true)
    }

    static func authorized(prompt:Bool)->Bool {
        var options:[String:Any]=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:prompt]
        if #available(macOS 27.3,*) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String]="com.brave.Browser"
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func matches(_ label:String,control:Self)->Bool {
        let w=SpeechGate.words(label)
        switch control {
        case .next:return ["next","next song","next track"].contains(w)
        case .previous:return ["previous","previous song","previous track"].contains(w)
        case .pause:return ["pause","pause music","pause song"].contains(w)
        case .resume:return ["play","resume","play music","play song"].contains(w)
        }
    }
    func press() -> String {
        guard let brave=NSRunningApplication.runningApplications(withBundleIdentifier:"com.brave.Browser").first else {return "Brave isn't running."}
        guard Self.authorized(prompt:false) else {return "Brave player access is blocked. Open Alice controls and click Connect Brave to grant the required permission."}
        let root=AXUIElementCreateApplication(brave.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.4)
        func value(_ el:AXUIElement,_ key:String)->AnyObject? {
            var v:CFTypeRef?
            guard AXUIElementCopyAttributeValue(el,key as CFString,&v) == .success else {return nil}
            return v
        }
        func label(_ el:AXUIElement)->String {
            for key in ["AXTitle","AXDescription","AXHelp"] {
                if let s=value(el,key) as? String,!s.isEmpty {return s}
            }
            return ""
        }
        let windows=value(root,"AXWindows") as? [AXUIElement] ?? []
        let deadline=Date().addingTimeInterval(5)
        for window in windows where label(window).contains("YouTube Music") {
            var queue=[(window,false,false)]
            var index=0
            while index<queue.count && index<1800 && Date()<deadline && !Task.isCancelled {
                let (node,web,bar)=queue[index]
                index+=1
                let role=value(node,"AXRole") as? String ?? ""
                var inside=web
                if role=="AXWebArea" {
                    guard let url=value(node,"AXURL") as? URL,url.host=="music.youtube.com" else {continue}
                    inside=true
                }
                let controls=bar || (inside && role=="AXToolbar" && label(node).lowercased().contains("player"))
                if controls && role=="AXButton" {
                    let name=label(node)
                    if Self.matches(name,control:self) {
                        guard !Task.isCancelled,AXUIElementPerformAction(node,kAXPressAction as CFString) == .success else {return "That player button didn't respond."}
                        switch self {
                        case .next:return "I pressed next."
                        case .previous:return "I pressed previous."
                        case .pause:return "I pressed pause."
                        case .resume:return "I pressed play."
                        }
                    }
                    if self == .pause && Self.matches(name,control:.resume) {return "Already paused."}
                    if self == .resume && Self.matches(name,control:.pause) {return "Already playing."}
                }
                if let children=value(node,"AXChildren") as? [AXUIElement] {
                    queue.append(contentsOf:children.map{($0,inside,controls)})
                }
            }
        }
        return "Keep YouTube Music selected in a Brave window so I can reach the player."
    }
}

struct MicWatchdog {
    private(set) var missing=0
    mutating func needsRecovery(frames:Int)->Bool {
        missing = frames==0 ? missing+1 : 0
        return missing>15
    }
}
