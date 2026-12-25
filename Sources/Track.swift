import AppKit

@MainActor enum Track {
    static var recent=[String]()
    static var lastQuery=""
    static var lastRequest=Date.distantPast
    static var inContext:Bool {Date().timeIntervalSince(lastRequest)<180}
    static func reset(){recent=[];lastQuery="";lastRequest = .distantPast}

    static func searchURL(_ q:String)->URL {
        var c=URLComponents(string:"https://music.youtube.com/search")!
        c.queryItems=[URLQueryItem(name:"q",value:q)]
        return c.url!
    }
    static func matches(_ html:String)->[String] {
        let pattern=#""videoRenderer":\s*\{"videoId":"([a-zA-Z0-9_-]{11})""#
        guard let regex=try? NSRegularExpression(pattern:pattern) else {return []}
        let s=html as NSString
        return regex.matches(in:html,range:NSRange(location:0,length:s.length)).prefix(12).map{s.substring(with:$0.range(at:1))}
    }
    static func candidates(_ q:String) async -> [String] {
        if ["badshah","bad shah","badshah songs","badshah music","party","party music","party songs"].contains(q) {
            return ["nFjVlf2r9_Q","PYmKIMwXsSg","mvCWGL_r-Zg"]
        }
        if q.isEmpty {return ["1cEy4UyYHI0","nFjVlf2r9_Q"]}
        var c=URLComponents(string:"https://www.youtube.com/results")!
        c.queryItems=[URLQueryItem(name:"search_query",value:q+" official music video")]
        var request=URLRequest(url:c.url!,timeoutInterval:9)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/131.0 Safari/537.36",forHTTPHeaderField:"User-Agent")
        guard let data=try? await Awareness.fetch(request),data.count<4000000 else {return []}
        return matches(String(decoding:data,as:UTF8.self))
    }
    static func play(_ q:String,change:Bool=false) async -> String {
        let workspace=NSWorkspace.shared
        guard let brave=workspace.urlForApplication(withBundleIdentifier:"com.brave.Browser") else {return "I can't find Brave."}
        let choices=await candidates(q)
        guard !Task.isCancelled else {return ""}
        let id=choices.first(where:{!recent.suffix(2).contains($0)}) ?? choices.first(where:{$0 != recent.last}) ?? (change ? nil : choices.first)
        let url=id.flatMap{URL(string:"https://music.youtube.com/watch?v="+$0+"&list=RDAMVM"+$0+"&start_radio=1")} ?? searchURL(q)
        if change && id==nil {return "I couldn't find a different track."}
        do {
            // Only fixed watch URLs with validated eleven-character IDs enter the script.
            let wasActive=BraveAudio.active()
            var reused=false
            if MusicPlayer.automationAllowed(),let id,id.range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil,
               !NSRunningApplication.runningApplications(withBundleIdentifier:"com.brave.Browser").isEmpty {
                let script="""
                with timeout of 3 seconds
                    tell application id "com.brave.Browser"
                        repeat with w in windows
                            set t to active tab of w
                            if URL of t starts with "https://music.youtube.com/" then
                                set URL of t to "\(url.absoluteString)"
                                return "sent"
                            end if
                        end repeat
                    end tell
                end timeout
                """
                var err:NSDictionary?
                reused=NSAppleScript(source:script)?.executeAndReturnError(&err).stringValue=="sent"
            }
            if !reused {
                try Task.checkCancellation()
                _ = try await workspace.open([url],withApplicationAt:brave,configuration:.init())
            }
            lastRequest=Date()
            lastQuery=q
            guard let id else {return "I opened the search results. I couldn't pick a track."}
            recent=Array((recent+[id]).suffix(8))
            let requested=id=="nFjVlf2r9_Q" ? "Paani Paani by Badshah" : (change ? "another track" : "the track")
            for _ in 0..<6 {
                try await Task.sleep(for:.milliseconds(500))
                if !wasActive && BraveAudio.active() {
                    if q.isEmpty && !change {return "Brave audio started. Your procrastination has a soundtrack."}
                    return "I requested "+requested+". Brave audio started."
                }
            }
            if BraveAudio.active() {return "Brave has audio, but I can't confirm the track."}
            return "I requested "+requested+". I can't confirm playback."
        } catch {return "Brave couldn't open the music link."}
    }
}
