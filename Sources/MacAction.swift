import AppKit

enum MacAction:Equatable {
    case music, track(String), open(String), website(String), player(MusicPlayer)

    static let websites=["youtube":"https://www.youtube.com/","youtube music":"https://music.youtube.com/","instagram":"https://www.instagram.com/","whatsapp web":"https://web.whatsapp.com/","gmail":"https://mail.google.com/"]
    static let apps=["brave":"com.brave.Browser","brave browser":"com.brave.Browser","calculator":"com.apple.calculator","safari":"com.apple.Safari","finder":"com.apple.finder","notes":"com.apple.Notes","davinci resolve":"com.blackmagic-design.DaVinciResolve","resolve":"com.blackmagic-design.DaVinciResolve", "whatsapp":"net.whatsapp.WhatsApp", "telegram":"ru.keepcoder.Telegram", "discord":"com.hnc.Discord", "mail":"com.apple.mail", "email":"com.apple.mail", "calendar":"com.apple.iCal", "reminders":"com.apple.reminders", "messages":"com.apple.MobileSMS", "clock":"com.apple.clock", "blender":"org.blenderfoundation.blender", "system settings":"com.apple.systempreferences","settings":"com.apple.systempreferences","photos":"com.apple.Photos","preview":"com.apple.Preview","activity monitor":"com.apple.ActivityMonitor","app store":"com.apple.AppStore","firefox":"org.mozilla.firefox","chrome":"com.google.Chrome","google chrome":"com.google.Chrome","vlc":"org.videolan.vlc","music":"com.apple.Music","shortcuts":"com.apple.shortcuts"]
    static func parse(_ text:String)->MacAction? {
        guard !Flow.incomplete(text) else {return nil}
        let w=CommandWords.normalize(text)
        if let control=MusicPlayer.parse(w) {return .player(control)}
        let pattern=#"^(?:(?:i m|i am|im) (?:so |really )?(?:bored|board) )?(?:(?:can|could|would) you )?(?:please )?(?:play|put on|start) (?:me )?(?:some |a little )?(?:(?:youtube|you tube|yt) )?music(?: on (?:youtube|you tube|yt)(?: music)?)?(?: in brave)?(?: please)?$"#
        if w.range(of:pattern,options:.regularExpression) != nil {return .music}
        if ["play song","play a song","play some songs","play something"].contains(w) {return .music}
        if ["show me my notes","open my notes","show my notes"].contains(w) {return .open("com.apple.Notes")}
        if let prefix=["play some ","play me ","play ","put on "].first(where:w.hasPrefix) {
            let q=String(w.dropFirst(prefix.count))
            guard q.count<=90,!q.isEmpty,!q.hasPrefix("music "),q.range(of:#"\b(and|then) (delete|send|open|launch|run|close|quit|stop|start|install|remove)\b"#,options:.regularExpression) == nil,!["a game","chess","with me","a video","a movie"].contains(q) else {return nil}
            return .track(q)
        }

        guard let verb=["open ","launch ","start ","switch to ","show ","bring up "].first(where:w.hasPrefix) else {return nil}
        let name=String(w.dropFirst(verb.count)).replacingOccurrences(of:#"^(my|the) | app$"#,with:"",options:.regularExpression)
        if let id=apps[name] {return .open(id)}
        if let url=websites[name] {return .website(url)}
        return nil
    }

    @MainActor func run() async -> String {
        guard !Task.isCancelled else {return "Cancelled."}
        let workspace=NSWorkspace.shared
        let config=NSWorkspace.OpenConfiguration()
        config.activates=true
        do {
            switch self {
            case .player(let control):
                if control == .next && Track.inContext && !MusicPlayer.authorized(prompt:false) {
                    return await Track.play(Track.lastQuery,change:true)
                }
                let task=Task.detached {control.press()}
                return await withTaskCancellationHandler(operation:{await task.value},onCancel:{task.cancel()})
            case .music:return await Track.play("")
            case .track(let q):return await Track.play(q)
            case .website(let address):
                guard let url=URL(string:address),let brave=workspace.urlForApplication(withBundleIdentifier:"com.brave.Browser") else {return "Brave isn't available."}
                _ = try await workspace.open([url],withApplicationAt:brave,configuration:config)
                return "Opened "+(url.host ?? "the website")+" in Brave."
            case .open(let id):
                guard let app=workspace.urlForApplication(withBundleIdentifier:id) else {return "I couldn't find that app."}
                let launched=try await workspace.openApplication(at:app,configuration:config)
                for _ in 0..<15 {
                    if workspace.frontmostApplication?.processIdentifier==launched.processIdentifier {return (launched.localizedName ?? "The app")+" is open."}
                    try await Task.sleep(for:.milliseconds(100))
                }
                return launched.isTerminated ? "The app closed before I could verify it." : (launched.localizedName ?? "The app")+" is running, but I couldn't verify focus."
            }
        } catch {return self == .music ? "Brave couldn't open YouTube Music." : "I couldn't open that app."}
    }
}
