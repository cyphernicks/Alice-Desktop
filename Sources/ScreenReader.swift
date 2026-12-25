import AppKit
import ApplicationServices

// Read only the foreground window, only on a direct user request.
// No screenshot, microphone stream, hidden browser tab, or cloud upload.
enum ScreenReader {
    static func asked(_ text:String)->Bool {
        let w=Awareness.words(text)
        return ["read my screen","read the screen","read this window","summarize my screen","summarize this window","what s on my screen","what is on my screen","read this chat","summarize this chat","read this email","summarize this email","read this message","summarize this message","read this page","summarize this page"].contains(w)
    }
    static func clean(_ text:String)->String {
        let s=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !s.isEmpty else {return ""}
        if s.range(of:#"(?i)\b(password|passcode|recovery code|verification code|one.time code|api key|private key|security code|credit card number|secret token)\b"#,options:.regularExpression) != nil {return "[sensitive field omitted]"}
        return String(s.prefix(450))
    }
    @MainActor static func snapshot() async -> (String,String?) {
        guard let app=NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !["com.alice.desktop-companion","com.alice.personal-assistant"].contains(app.bundleIdentifier ?? "")
        else {return ("Select the window you want me to read, then ask by voice.",nil)}
        let name=app.localizedName ?? "the current app"
        let id=app.bundleIdentifier ?? ""
        if ["com.apple.keychainaccess","com.apple.Passwords","com.apple.systempreferences","com.apple.loginwindow"].contains(id) || name.lowercased().contains("password") {return ("I won't read a password or settings window.",nil)}
        guard AXIsProcessTrusted() else {return ("Screen reading needs Accessibility permission for Alice. Open Privacy & Security → Accessibility; then retry.",nil)}
        let pid=app.processIdentifier
        let task=Task.detached { () -> (String,String?) in
            let root=AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root,0.22)
            func value(_ e:AXUIElement,_ k:String)->AnyObject? {
                var result:CFTypeRef?
                guard AXUIElementCopyAttributeValue(e,k as CFString,&result) == .success else {return nil}
                return result
            }
            guard let focused=value(root,kAXFocusedWindowAttribute), CFGetTypeID(focused)==AXUIElementGetTypeID() else {return ("I couldn't access the focused window in "+name+".",nil)}
            let window=focused as! AXUIElement
            let title=clean(value(window,kAXTitleAttribute) as? String ?? "")
            if title == "[sensitive field omitted]" {return ("That window may contain sensitive information. I won't read it.",nil)}
            if let field=value(root,kAXFocusedUIElementAttribute), CFGetTypeID(field)==AXUIElementGetTypeID() {
                let element=field as! AXUIElement
                let role=value(element,kAXSubroleAttribute) as? String ?? ""
                if role==kAXSecureTextFieldSubrole {return ("A password field is focused. Switch to ordinary content first.",nil)}
            }
            var queue=[window], i=0, total=0, lines=[String](), seen=Set<String>()
            let deadline=Date().addingTimeInterval(3)
            while i<queue.count && i<700 && total<5500 && Date()<deadline && !Task.isCancelled {
                let e=queue[i];i+=1
                let role=value(e,kAXRoleAttribute) as? String ?? ""
                let subrole=value(e,kAXSubroleAttribute) as? String ?? ""
                if subrole==kAXSecureTextFieldSubrole || role=="AXTextField" || role=="AXSearchField" || role=="AXTextArea" || role=="AXMenu" || role=="AXMenuBar" {continue}
                if role=="AXStaticText" || role=="AXHeading" || role=="AXLink" {
                    let raw=(value(e,kAXValueAttribute) as? String) ?? (value(e,kAXTitleAttribute) as? String) ?? ""
                    let s=clean(raw)
                    if !s.isEmpty,seen.insert(s).inserted {lines.append(s);total+=s.count}
                }
                if let children=value(e,kAXChildrenAttribute) as? [AXUIElement] {queue.append(contentsOf:children.prefix(700))}
            }
            guard !Task.isCancelled else {return ("Cancelled.",nil)}
            guard !lines.isEmpty else {return ("I couldn't extract readable text from this window. It may not expose accessibility text.",nil)}
            return ("Visible accessibility text from "+name+(title.isEmpty ? "":" — "+title),lines.joined(separator:"\n"))
        }
        return await withTaskCancellationHandler(operation:{await task.value},onCancel:{task.cancel()})
    }
}
