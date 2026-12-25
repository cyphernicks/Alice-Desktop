import AppKit
import CoreWLAN
import CoreBluetooth

// Only explicitly supported operations enter the action layer. Never execute model-produced commands.
enum Utility:Equatable {
    case radio(String,Bool), radioStatus(String), closeBrave, closeApp(String), settings(String), unsupported
    static func parse(_ text:String)->Self? {
        let w=CommandWords.normalize(text)
        let normalized=w.replacingOccurrences(of:"wi fi",with:"wifi")
        for radio in ["wifi","bluetooth"] {
            if ["turn on \(radio)","turn \(radio) on","enable \(radio)","switch on \(radio)","switch \(radio) on"].contains(normalized) {return .radio(radio,true)}
            if ["turn off \(radio)","turn \(radio) off","disable \(radio)","switch off \(radio)","switch \(radio) off"].contains(normalized) {return .radio(radio,false)}
            if ["is \(radio) on","is \(radio) off","is \(radio) enabled","\(radio) status","check \(radio)","\(radio) on","\(radio) off","\(radio) is on","\(radio) is off","\(radio) is still off","\(radio) is still on","\(radio)"].contains(normalized) {return .radioStatus(radio)}
            if ["open \(radio) settings","show \(radio) settings"].contains(normalized) {return .settings(radio)}
        }
        if ["close brave","quit brave","close brave browser","brave close brave","brave close"].contains(w) {return .closeBrave}
        if let prefix=["quit ","close ","exit "].first(where:w.hasPrefix),
           let bundle=MacAction.apps[String(w.dropFirst(prefix.count))],
           !["com.apple.finder","com.apple.systempreferences","com.apple.Terminal"].contains(bundle) {return .closeApp(bundle)}
        if w.range(of:#"^(?:turn |toggle |enable |disable |switch |close |quit |open |launch |run |install |delete |send |read |reply |change |set )"#,options:.regularExpression) != nil {
            // Questions about how to do these things still go to conversation, not automation.
            return .unsupported
        }
        return nil
    }
    func acceptsConfirmation(_ text:String)->Bool {
        guard case .radio(let name,let on)=self else{return false}
        let phrase=CommandWords.normalize(text).replacingOccurrences(of:"wi fi",with:"wifi")
        let desired=on ? "on":"off"
        return ["confirm \(name) \(desired)","\(name) \(desired)","yes turn \(name) \(desired)","yes turn \(desired) \(name)","yes \(name) \(desired)"].contains(phrase)
    }
    var confirmation: String? {
        if case .radio(let name,let on)=self {return "Confirm \(name) \(on ? "on":"off")"}
        return nil
    }
    @MainActor func run() async -> String {
        guard !Task.isCancelled else {return "Cancelled."}
        switch self {
        case .closeBrave,.closeApp:
            let id:String
            if case .closeApp(let bundle)=self {id=bundle} else {id="com.brave.Browser"}
            let apps=NSRunningApplication.runningApplications(withBundleIdentifier:id)
            let name=apps.first?.localizedName ?? MacAction.apps.first(where:{$0.value==id})?.key.capitalized ?? "The app"
            guard !apps.isEmpty else {return name+" is already closed."}
            for app in apps { _=app.terminate() }
            for _ in 0..<20 {
                if apps.allSatisfy(\.isTerminated) {return name+" is closed."}
                do {try await Task.sleep(for:.milliseconds(150))} catch {return "Cancelled."}
            }
            return "I requested a normal quit. "+name+" is still open; check for a confirmation dialog."
        case .settings(let radio):
            let pane=radio=="wifi" ? "com.apple.wifi-settings-extension":"com.apple.BluetoothSettings"
            let ok=NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:"+pane)!)
            return ok ? "I requested the \(radio) settings." : "Open System Settings and select \(radio)."
        case .radio(let radio,let on):
            if radio=="wifi" {
                guard let interface=CWWiFiClient.shared().interface() else {return "I couldn't find your Wi-Fi interface."}
                do {try interface.setPower(on)} catch {return "macOS refused the Wi-Fi change. Use System Settings."}
                return interface.powerOn()==on ? "Wi-Fi is \(on ? "on":"off")." : "I couldn't verify the Wi-Fi change."
            }
            return await Self.bluetooth(on)
        case .radioStatus(let radio):
            if radio=="wifi" {
                guard let interface=CWWiFiClient.shared().interface() else {return "I couldn't find your Wi-Fi interface."}
                return "Wi-Fi is \(interface.powerOn() ? "on":"off")."
            }
            return await Self.bluetooth(nil)
        case .unsupported:return "I can't run that command yet. I won't pretend I did."
        }
    }
    @MainActor private static func bluetooth(_ on:Bool?) async -> String {
        let task=Task.detached { ()->Bool? in
            let path="/opt/homebrew/bin/blueutil"
            guard FileManager.default.isExecutableFile(atPath:path) else {return nil}
            func call(_ args:[String])->String? {
                guard !Task.isCancelled else {return nil}
                let process=Process(),pipe=Pipe()
                process.executableURL=URL(fileURLWithPath:path);process.arguments=args
                process.standardOutput=pipe;process.standardError=FileHandle.nullDevice
                do {try process.run()} catch {return nil}
                let deadline=Date().addingTimeInterval(3)
                while process.isRunning && Date()<deadline && !Task.isCancelled {Thread.sleep(forTimeInterval:0.05)}
                if process.isRunning {process.terminate();return nil}
                guard process.terminationStatus==0 else {return nil}
                return String(data:pipe.fileHandleForReading.readDataToEndOfFile(),encoding:.utf8)?.trimmingCharacters(in:.whitespacesAndNewlines)
            }
            if let on {
                guard call(["--power",on ? "1":"0"]) != nil else {return nil}
                for _ in 0..<8 {
                    guard !Task.isCancelled else{return nil}
                    if call(["--power"]) == (on ? "1":"0") {return on}
                    do {try await Task.sleep(for:.milliseconds(250))} catch {return nil}
                }
            }
            guard let status=call(["--power"]),["0","1"].contains(status) else {return nil}
            return status=="1"
        }
        let helperState=await withTaskCancellationHandler(operation:{await task.value},onCancel:{task.cancel()})
        guard !Task.isCancelled else{return "Cancelled."}
        if let helperState {return bluetoothReply(actual:helperState,requested:on)}
        // Read-only public macOS API. Initializing it only after an explicit radio request
        // allows macOS to handle the permission prompt. It cannot toggle radio power.
        let reader=BluetoothStateReader()
        for _ in 0..<30 {
            switch reader.manager.state {
            case .poweredOn:return bluetoothReply(actual:true,requested:on)
            case .poweredOff:return bluetoothReply(actual:false,requested:on)
            case .unauthorized:return "I need Bluetooth permission in System Settings, Privacy & Security, Bluetooth. I haven't verified any change."
            case .unsupported:return "This Mac reports Bluetooth is unavailable. No change verified."
            default:break
            }
            do {try await Task.sleep(for:.milliseconds(100))} catch {return "Cancelled."}
        }
        return "I couldn't verify Bluetooth. Check System Settings, Bluetooth, and Alice's Bluetooth permission."
    }
    static func bluetoothReply(actual:Bool,requested:Bool?)->String {
        let state=actual ? "on":"off"
        if let requested,requested != actual {return "Bluetooth is still \(state). macOS didn't apply the requested change. Open Bluetooth settings to change it manually."}
        return "Bluetooth is \(state)."
    }
}

private final class BluetoothStateReader:NSObject,CBCentralManagerDelegate {
    lazy var manager=CBCentralManager(delegate:self,queue:.main,options:[CBCentralManagerOptionShowPowerAlertKey:false])
    func centralManagerDidUpdateState(_ central:CBCentralManager) {}
}
