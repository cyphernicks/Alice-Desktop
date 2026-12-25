import AppKit
import IOKit.ps

enum DailyAction:Equatable {
    case battery, searchWeb(String), openFolder(String), volume(Int), mute(Bool)
    static func parse(_ text:String)->Self? {
        let w=Awareness.words(text).replacingOccurrences(of:#"^(?:(?:can|could|would) you )?(?:please )|^(?:can|could|would) you | please$"#,with:"",options:.regularExpression)
        if ["battery","battery status","what s my battery","how much battery is left","check battery","how much battery do i have","is my mac charging"].contains(w) {return .battery}
        if ["mute volume","mute sound","mute my mac"].contains(w) {return .mute(true)}
        if ["unmute volume","unmute sound","unmute my mac"].contains(w) {return .mute(false)}
        if let match=w.range(of:#"^(?:set |change )?(?:the )?volume (?:to )?[0-9]{1,3}(?: percent)?$"#,options:.regularExpression),
           match==w.startIndex..<w.endIndex,
           let n=w.split(separator:" ").compactMap({Int($0)}).first,(0...100).contains(n) {return .volume(n)}
        for (phrase,folder) in [("open downloads","Downloads"),("open documents","Documents"),("open desktop","Desktop"),("open my movies","Movies"),("open pictures","Pictures"),("open alice folder","Documents/Alice")] {
            if w==phrase {return .openFolder(folder)}
        }
        for prefix in ["google ","search google for ","open search for "] where w.hasPrefix(prefix) {
            let q=String(w.dropFirst(prefix.count))
            if !q.isEmpty,q.count<=180 {return .searchWeb(q)}
        }
        return nil
    }
    @MainActor func run() async -> Awareness {
        guard !Task.isCancelled else {return Awareness(line:"Cancelled.")}
        switch self {
        case .battery:
            guard let info=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
                  let sources=IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {return Awareness(line:"Battery information isn't available.")}
            for source in sources {
                guard let d=IOPSGetPowerSourceDescription(info,source)?.takeUnretainedValue() as? [String:Any],
                      let n=d[kIOPSCurrentCapacityKey] as? Int,let max=d[kIOPSMaxCapacityKey] as? Int,max>0 else {continue}
                let percent=Int((Double(n)*100/Double(max)).rounded())
                let charging=d[kIOPSIsChargingKey] as? Bool ?? false
                let ac=(d[kIOPSPowerSourceStateKey] as? String)==kIOPSACPowerValue
                return Awareness(line:"Battery is at \(percent) percent. "+(charging ? "Charging.":ac ? "Connected to power.":"Running on battery."))
            }
            return Awareness(line:"I couldn't read your battery.")
        case .searchWeb(let query):
            var url=URLComponents(string:"https://www.google.com/search")!
            url.queryItems=[.init(name:"q",value:query)]
            guard let link=url.url,NSWorkspace.shared.open(link) else {return Awareness(line:"Couldn't open the web search.")}
            return Awareness(line:"Opened the search results.",source:link)
        case .openFolder(let name):
            let url=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(name,isDirectory:true)
            return Awareness(line:NSWorkspace.shared.open(url) ? "Opened "+name+"." : "Couldn't open "+name+".")
        case .volume(let n):return Awareness(line:await Self.audio("set volume output volume \(n)\nreturn output volume of (get volume settings)",expected:String(n),success:"Volume set to \(n) percent."))
        case .mute(let on):return Awareness(line:await Self.audio("set volume output muted \(on)\nreturn output muted of (get volume settings)",expected:String(on),success:on ? "Muted.":"Unmuted."))
        }
    }
    private static func audio(_ script:String,expected:String,success:String) async -> String {
        let task=Task.detached { ()->String in
            guard !Task.isCancelled else {return "Cancelled."}
            var error:NSDictionary?
            guard let value=NSAppleScript(source:script)?.executeAndReturnError(&error).stringValue,
                  error==nil,value.lowercased()==expected else {return "I couldn't verify the volume change."}
            return success
        }
        return await withTaskCancellationHandler(operation:{await task.value},onCancel:{task.cancel()})
    }
}
