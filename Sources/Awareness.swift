import AppKit

struct Awareness {
    let line:String
    var source:URL? = nil

    @MainActor private static var lastExternalApp="unknown"
    @MainActor static func noteApp(_ app:NSRunningApplication?) {
        guard let app,app.processIdentifier != ProcessInfo.processInfo.processIdentifier,app.bundleIdentifier != "com.alice.personal-assistant",app.bundleIdentifier != "com.alice.desktop-companion",let name=app.localizedName else {return}
        lastExternalApp=name
    }
    @MainActor static var app:String {
        noteApp(NSWorkspace.shared.frontmostApplication)
        return lastExternalApp
    }
    static func suggestion(_ app:String)->String? {
        if app.contains("Resolve") || app.contains("Premiere") || app.contains("Final Cut") {
            return ["Try watching the opening muted. If the cut still lands, keep it.","Try letting the next scene's audio arrive a beat before the picture."].randomElement()
        }
        if app.contains("Lightroom") || app.contains("Photoshop") {
            return "Before you grade the whole set, compare one daylight portrait with one in shade."
        }
        return nil
    }
    static func words(_ text:String)->String {
        SpeechGate.words(text).replacingOccurrences(of:"^(hey )?alice ",with:"",options:.regularExpression)
    }
    // Normalize conversational framing only for factual queries, not side effects.
    static func questionWords(_ text:String)->String {
        words(text).replacingOccurrences(of:#"^(?:(?:so|well|okay|ok|hey) )+"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"^(?:(?:can|could|would) you (?:please )?tell me |tell me |do you know )"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"(?: (?:right now|now|please|alice))+$"#,with:"",options:.regularExpression)
    }
    static func clockReply(_ text:String,now:Date=Date())->String? {
        let q=questionWords(text)
        if ["what time is it","what s the time","what is the time","the time","check the time","check time","current time","the time","time","what time it is","what time","what s time","what time is it in india"].contains(q) {
            return "It's "+now.formatted(date:.omitted,time:.shortened)+"."
        }
        if ["what day is it","what s the date","what s today s date","what is today s date","what is the date","what date is it","what s today","what is today","today s date","date","what day is","what day is today","what day is it today","what s the day"].contains(q) {
            return "It's "+now.formatted(date:.complete,time:.omitted)+"."
        }
        return nil
    }
    @MainActor static func lookup(_ text:String) async -> Awareness? {
        let w=words(text)
        if let clock=clockReply(text) {return Awareness(line:clock)}
        if ["what app am i using","what s open","what am i doing","what should i do next"].contains(w) {
            let name=app
            if name=="unknown" {return Awareness(line:"I can’t tell which app is in front right now.")}
            return Awareness(line:"The front app is "+name+". "+(suggestion(name) ?? "I can only see its name."))
        }
        let news=["news","latest news","what s happening right now","what is happening right now","what s happening","what s new","morning briefing","give me the news","what s the latest news","headlines"].contains(w)
        let prefixes=["latest news about ","latest news on ","news about ","news on ","search the web for ","search for ","look up ","search "]
        let prefix=prefixes.first(where:w.hasPrefix)
        guard news || prefix != nil else {return nil}
        if Task.isCancelled {return nil}
        let q=String(w.dropFirst(prefix?.count ?? w.count).prefix(160))
        let headlines=news || prefix?.contains("news")==true
        var url=URLComponents(string:headlines ? "https://news.google.com/rss"+(q.isEmpty ? "" : "/search") : "https://en.wikipedia.org/w/api.php")!
        var params=headlines ? ["hl":"en-IN","gl":"IN","ceid":"IN:en"] : ["action":"query","generator":"search","gsrsearch":q,"gsrlimit":"1","prop":"extracts|info","inprop":"url","exintro":"1","explaintext":"1","exsentences":"2","format":"json","formatversion":"2"]
        if headlines && !q.isEmpty {params["q"]=q+" when:2d"}
        url.queryItems=params.map{URLQueryItem(name:$0.key,value:$0.value)}
        var fallback=URLComponents(string:"https://duckduckgo.com/")!
        fallback.queryItems=[URLQueryItem(name:"q",value:q.isEmpty ? "India news today":q)]
        do {
            var request=URLRequest(url:url.url!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:9)
            request.setValue("AliceDesktop/2.0 (personal macOS reference reader)",forHTTPHeaderField:"User-Agent")
            let data=try await fetch(request)
            try Task.checkCancellation()
            if headlines {
                let doc=try XMLDocument(data:data,options:[.nodeLoadExternalEntitiesNever])
                let items=try doc.nodes(forXPath:"/rss/channel/item") as? [XMLElement] ?? []
                let titles=items.prefix(2).compactMap{$0.elements(forName:"title").first?.stringValue}
                if !titles.isEmpty {
                    let link=items.first?.elements(forName:"link").first?.stringValue ?? ""
                    let source=URL(string:link)
                    return Awareness(line:"Google News"+(q.isEmpty ? " India":"")+". "+titles.joined(separator:". "),source:source?.scheme=="https" && source?.host=="news.google.com" ? source:nil)
                }
            } else {
                struct Result:Decodable {
                    struct Query:Decodable {
                        struct Page:Decodable {let extract:String;let fullurl:URL}
                        let pages:[Page]
                    }
                    let query:Query
                }
                if let page=try JSONDecoder().decode(Result.self,from:data).query.pages.first,!page.extract.isEmpty,page.fullurl.host=="en.wikipedia.org",page.fullurl.scheme=="https" {
                    return Awareness(line:"From Wikipedia. "+String(page.extract.prefix(380)),source:page.fullurl)
                }
            }
        } catch {}
        if Task.isCancelled {return nil}
        return Awareness(line:"I couldn't verify that live. I've left a search link.",source:fallback.url)
    }

    static func fetch(_ request:URLRequest) async throws -> Data {
        do {
            let (data,response)=try await URLSession.shared.data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode==200 else {throw URLError(.badServerResponse)}
            return data
        } catch let error as URLError where error.code == .cannotFindHost {
            // Some environments only expose DNS through the command-line proxy.
            try Task.checkCancellation()
            return try await Task.detached {
                let process=Process(),pipe=Pipe()
                process.executableURL=URL(fileURLWithPath:"/usr/bin/curl")
                process.arguments=["-q","-fsS","--max-time","9","--max-filesize","3000000","-A",request.value(forHTTPHeaderField:"User-Agent") ?? "AliceDesktop",request.url?.absoluteString ?? ""]
                process.standardOutput=pipe
                try process.run()
                let data=pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus==0 else {throw URLError(.badServerResponse)}
                return data
            }.value
        }
    }
}
