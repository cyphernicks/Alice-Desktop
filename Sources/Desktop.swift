import AppKit
import SwiftUI
import Combine

struct Figure: View {
    @ObservedObject var session:Conversation
    static let image=Bundle.main.resourceURL.flatMap{NSImage(contentsOf:$0.appendingPathComponent("Alice.png"))} ?? NSImage(size:NSSize(width:1024,height:1536))
    @Environment(\.accessibilityReduceMotion) var reduced
    let artwork:Image
    let mood:AliceMood
    init(session:Conversation, outfit:NSImage,mood:AliceMood) {
        self.session=session
        self.artwork=Image(nsImage:outfit)
        self.mood=mood
    }
    var body:some View {
        TimelineView(.animation(minimumInterval:session.talking ? 1/30 : 1/20,paused:reduced && !session.talking)){ tick in
            let t=tick.date.timeIntervalSinceReferenceDate
            let m=AliceMotion.frame(t,speech:session.level(),listening:session.active && !session.talking,reduced:reduced,mood:mood)
            Canvas {context,size in
                // The original is a full-height transparent character. Preserve her exact design.
                let scale=min(size.height/1536,size.width/450)
                var c=context
                c.translateBy(x:size.width/2,y:size.height)
                c.scaleBy(x:scale,y:scale)
                c.translateBy(x:-512,y:-1536)
                // A fine stack of overlapping bands makes motion gradual from fixed feet to shoulders.
                // Each band samples the original image (no replacement face or background).
                let band=96.0
                for i in 0..<16 {
                    let top=Double(i)*band
                    let weight=pow(max(0,1-(top+48)/1536),1.75)
                    let dx=m.sway*weight
                    let dy=(m.breath+m.nod)*weight
                    var slice=c
                    slice.clip(to:Path(CGRect(x:0,y:top-1,width:1024,height:band+2)))
                    slice.translateBy(x:dx,y:dy)
                    slice.draw(artwork,in:CGRect(x:0,y:0,width:1024,height:1536))
                }
                // Eyes and mouth follow the upper face band.
                let faceWeight=pow(1-144.0/1536,1.75)
                c.translateBy(x:m.sway*faceWeight,y:(m.breath+m.nod)*faceWeight)
                if m.blink>0.04 {
                    for (x,y,tilt) in [(475.0,145.0,0.0),(543.0,136.0,-10.0)] {
                        var eye=c
                        eye.translateBy(x:x,y:y)
                        eye.rotate(by:.degrees(tilt))
                        // The upper and lower lids meet gradually instead of popping on as circles.
                        let amount=m.blink
                        var lid=Path()
                        lid.move(to:CGPoint(x:-21,y:-5))
                        lid.addQuadCurve(to:CGPoint(x:20,y:-5),control:CGPoint(x:0,y:-15))
                        lid.addQuadCurve(to:CGPoint(x:-21,y:-5),control:CGPoint(x:0,y:-12+21*amount))
                        eye.fill(lid,with:.linearGradient(Gradient(colors:[Color(red:0.96,green:0.71,blue:0.57),Color(red:1,green:0.79,blue:0.65)]),startPoint:CGPoint(x:0,y:-14),endPoint:CGPoint(x:0,y:8)))
                        if amount>0.6 {
                            var lash=Path();lash.move(to:CGPoint(x:-19,y:-2+5*amount))
                            lash.addQuadCurve(to:CGPoint(x:19,y:-3+5*amount),control:CGPoint(x:0,y:8*amount))
                            eye.stroke(lash,with:.color(Color(red:0.22,green:0.12,blue:0.10).opacity(amount)),style:StrokeStyle(lineWidth:1.8,lineCap:.round))
                        }
                    }
                }
                if m.mouth>0.015 {
                    var face=c
                    face.translateBy(x:516,y:191)
                    face.rotate(by:.degrees(-8))
                    let v=m.mouth
                    let w=13+2*v, h=1+8*v
                    var mouth=Path();mouth.move(to:CGPoint(x:-w,y:0))
                    mouth.addQuadCurve(to:CGPoint(x:w,y:0),control:CGPoint(x:0,y:-h*0.52))
                    mouth.addQuadCurve(to:CGPoint(x:-w,y:0),control:CGPoint(x:0,y:1.55*h))
                    face.opacity=min(1,v*4)
                    face.fill(mouth,with:.linearGradient(Gradient(colors:[Color(red:0.15,green:0.045,blue:0.045),Color(red:0.43,green:0.15,blue:0.15)]),startPoint:CGPoint(x:0,y:-h*0.3),endPoint:CGPoint(x:0,y:h)))
                    if v>0.42 {
                        var teeth=Path();teeth.move(to:CGPoint(x:-w*0.48,y:0))
                        teeth.addQuadCurve(to:CGPoint(x:w*0.48,y:0),control:CGPoint(x:0,y:1.4))
                        face.stroke(teeth,with:.color(Color(red:0.91,green:0.81,blue:0.72).opacity(min(0.8,(v-0.42)*2))),style:StrokeStyle(lineWidth:1.4,lineCap:.round))
                    }
                }
            }
        }
    }
}
struct Companion:View {
    @ObservedObject var session:Conversation
    @ObservedObject var wardrobe:DesktopWardrobe
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var working:Bool {session.talking || ["Thinking","Preparing voice","Connecting"].contains(session.state)}
    private var animation:Animation? {reduced ? nil : .easeInOut(duration:0.24)}
    var body:some View {
        GeometryReader { geo in
            HStack(alignment:.top,spacing:0) {
                if session.bubbleVisible || session.controlsOpen {
                    VStack(alignment:.trailing,spacing:8) {
                        if session.bubbleVisible {bubble.transition(.opacity.combined(with:.offset(x:8,y:3)))}
                        if session.controlsOpen {ScrollView {controls}.scrollIndicators(.hidden).transition(.opacity)}
                        Spacer(minLength:0)
                    }.frame(width:282).padding(.top,24)
                }
                ZStack(alignment:.bottom) {
                    Figure(session:session,outfit:wardrobe.image,mood:wardrobe.mood).accessibilityLabel("Alice 2.7.1, "+wardrobe.outfit.day+" outfit").overlay(DragSurface()).help("Drag Alice to move")
                    if session.hovering || session.controlsOpen || session.active || working {
                        HStack(spacing:13) {
                            Button {session.toggle()} label:{
                                Image(systemName:session.active ? "mic.fill":"mic.slash").foregroundStyle(session.active ? Color.mint : Color.white)
                            }.accessibilityLabel(session.active ? "End voice":"Start voice")
                            Button {session.controlsOpen.toggle();session.typing=session.controlsOpen} label:{Image(systemName:"ellipsis")}
                                .accessibilityLabel(session.controlsOpen ? "Hide controls":"Show controls")
                            if working {Button {session.interrupt()} label:{Image(systemName:"stop.fill")}.accessibilityLabel("Stop speaking")}
                        }.font(.system(size:13,weight:.medium)).buttonStyle(.plain).padding(.horizontal,12).padding(.vertical,9)
                            .background(.black.opacity(0.83),in:Capsule()).foregroundStyle(.white).padding(.bottom,5)
                            .transition(.opacity)
                    }
                }.frame(width:max(100,(geo.size.height-12)*0.29),height:geo.size.height-12)
                    .onHover {session.hovering=$0}
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.trailing).padding(6)
        }.environment(\.colorScheme,.dark)
            .animation(animation,value:session.bubbleVisible)
            .animation(animation,value:session.controlsOpen)
            .animation(animation,value:session.hovering)
    }
    private var bubble:some View {
        HStack(alignment:.top,spacing:0) {
            VStack(alignment:.leading,spacing:7) {
                HStack(spacing:5) {
                    Circle().fill(session.talking ? Color.mint : working ? Color.yellow : Color.white.opacity(0.45)).frame(width:5,height:5)
                    Text(session.talking ? "ALICE · SPEAKING" : session.state=="Thinking" ? "ALICE · THINKING" : "ALICE").font(.system(size:9,weight:.semibold)).tracking(1.25).foregroundStyle(.white.opacity(0.52))
                    Spacer()
                    Button {session.hideBubble()} label:{Image(systemName:"xmark").font(.system(size:9,weight:.semibold))}.buttonStyle(.plain).foregroundStyle(.white.opacity(0.45)).accessibilityLabel("Dismiss message")
                }
                Group {
                    if session.caption.count <= 155 && session.caption.filter({$0 == "\n"}).count <= 3 {
                        Text(session.caption).font(.system(size:14)).lineSpacing(3)
                            .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                    } else {
                        ScrollView {
                            Text(session.caption).font(.system(size:14)).lineSpacing(3)
                                .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        }.frame(height:124)
                    }
                }.foregroundStyle(.white.opacity(0.92))
                if let url=session.source {Link(url.host=="duckduckgo.com" ? "Open search":"View source",destination:url).font(.caption).foregroundStyle(.mint)}
            }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
                .background(.black.opacity(0.84),in:RoundedRectangle(cornerRadius:17))
                .overlay(RoundedRectangle(cornerRadius:17).strokeBorder(.white.opacity(0.12),lineWidth:0.7))
            Path {p in p.move(to:CGPoint(x:0,y:0));p.addLine(to:CGPoint(x:8,y:7));p.addLine(to:CGPoint(x:0,y:14));p.closeSubpath()}
                .fill(.black.opacity(0.84)).frame(width:8,height:14).padding(.top,25)
        }.shadow(color:.black.opacity(0.18),radius:10,y:4)
    }
    private var controls:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Alice 2.7.1 · Conversation").font(.system(size:12,weight:.semibold))
                Spacer()
                Button {session.controlsOpen=false;session.typing=false} label:{Image(systemName:"xmark")}.accessibilityLabel("Hide controls")
            }.foregroundStyle(.white.opacity(0.8))
            ScrollViewReader {proxy in
                ScrollView {
                    VStack(alignment:.leading,spacing:8) {
                        ForEach(Array(session.transcript.enumerated()),id:\.offset) { _,turn in
                            VStack(alignment:.leading,spacing:3) {
                                Text(turn.role=="user" ? "You":"Alice").font(.caption2).foregroundStyle(.white.opacity(0.46))
                                Text(turn.content).font(.system(size:12)).foregroundStyle(.white.opacity(0.9)).textSelection(.enabled)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                        Color.clear.frame(height:1).id("end")
                    }
                }.frame(height:100).onAppear {proxy.scrollTo("end",anchor:.bottom)}
                    .onChange(of:session.transcript.last?.content) {_,_ in proxy.scrollTo("end",anchor:.bottom)}
            }
            HStack {
                TextField("Ask Alice",text:$session.typed).textFieldStyle(.plain).onSubmit(send)
                Button(action:send){Image(systemName:"arrow.up.circle.fill")}.disabled(session.typed.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }.font(.system(size:13)).padding(9).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
            Divider().overlay(.white.opacity(0.08))
            HStack {
                Image(systemName:"tshirt")
                VStack(alignment:.leading,spacing:2) {
                    Text(wardrobe.outfit.name)
                    Text(wardrobe.mood.title + (wardrobe.manual == nil ? " · Auto":" · Preview")).font(.caption2).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Menu {
                    Button("Automatic by time & day") {wardrobe.select(nil)}
                    ForEach(AliceOutfit.allCases) {outfit in
                        Button(outfit.day + " — " + outfit.name) {wardrobe.select(outfit)}
                    }
                } label: {Image(systemName:wardrobe.manual == nil ? "calendar":"chevron.down")}
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Change outfit")
            }
            HStack {
                Button {session.toggle()} label:{Label(session.active ? "End voice":"Start voice",systemImage:session.active ? "mic.fill":"mic")}
                Spacer()
                Toggle("Voice",isOn:$session.voiceReplies).toggleStyle(.switch).controlSize(.mini)
            }
            HStack {
                Button {session.checkServices()} label:{Label(session.serviceStatus,systemImage:"cpu")}.help("Check local AI")
                Spacer()
                if !session.active {Button {session.testSpeech()} label:{Image(systemName:"stethoscope")}.accessibilityLabel("Test speech").disabled(session.checking)}
            }
            HStack {
                Toggle("Speak first",isOn:$session.speakFirst).toggleStyle(.switch).controlSize(.mini)
                Spacer()
                if !session.active {Button("Connect Brave"){session.connectBrave()}}
            }
            if session.active {
                HStack {Text(session.inputStatus);Spacer();ProgressView(value:session.meter).frame(width:42).accessibilityLabel("Mic level")}
                Text("Voice turns: \(session.recognizedTurns) · Reconnects: \(session.recognitionRestarts)").foregroundStyle(.white.opacity(0.5))
            }
        }.font(.system(size:11)).buttonStyle(.plain).padding(12).foregroundStyle(.white.opacity(0.83))
            .background(.black.opacity(0.88),in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(0.12),lineWidth:0.7))
            .padding(.trailing,8)
    }
    private func send(){let text=session.typed;session.typed="";session.ask(text)}
}
struct DragSurface:NSViewRepresentable {
    class Handle:NSView {
        override var acceptsFirstResponder:Bool {true}
        override func mouseDown(with event:NSEvent){window?.performDrag(with:event)}
    }
    func makeNSView(context:Context)->Handle {Handle()}
    func updateNSView(_ nsView:Handle,context:Context){}
}
// Only the currently worn sprite is held in memory. Date is checked independently
// of the render loop, so sleeping, changing timezone and Reduce Motion are safe.
@MainActor final class DesktopWardrobe:ObservableObject {
    @Published private(set) var outfit=AliceOutfit.automatic()
    @Published private(set) var mood=AliceMood.scheduled()
    @Published private(set) var image=Figure.image
    @Published private(set) var manual:AliceOutfit?
    private var manualUntil:Date?
    init(){refresh(force:true)}
    func select(_ choice:AliceOutfit?) {
        manual=choice
        manualUntil=choice == nil ? nil : Date().addingTimeInterval(15*60)
        refresh(force:true)
    }
    func refresh(force:Bool=false) {
        if let manualUntil, Date()>=manualUntil {
            manual=nil
            self.manualUntil=nil
        }
        let nextMood=AliceMood.scheduled()
        if nextMood != mood {mood=nextMood}
        let next=manual ?? AliceOutfit.automatic()
        guard force || next != outfit else {return}
        outfit=next
        if let url=Bundle.main.resourceURL?.appendingPathComponent("Outfits").appendingPathComponent(next.filename),
           let sprite=NSImage(contentsOf:url) {
            image=sprite
        } else {image=Figure.image}
    }
}
class KeyPanel:NSPanel { override var canBecomeKey:Bool {true} }
@MainActor final class Desktop:NSObject,NSApplicationDelegate {
    let session=Conversation()
    let wardrobe=DesktopWardrobe()
    private var wardrobeTimer:Timer?
    var panel:NSPanel!
    var icon:NSStatusItem!
    private var observation:AnyCancellable?
    private var chosenHeight:CGFloat=555
    private var resizeTask:DispatchWorkItem?
    private var appObserver:NSObjectProtocol?
    private var quitting=false
    func applicationDidFinishLaunching(_ notification:Notification){
        // A normal app identity makes it visible in Dock, Cmd-Tab and Force Quit.
        NSApp.setActivationPolicy(.regular)
        if let url=Bundle.main.resourceURL?.appendingPathComponent("Alice.icns"),let image=NSImage(contentsOf:url) {NSApp.applicationIconImage=image}
        installMainMenu()
        panel=KeyPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isFloatingPanel=true
        panel.isOpaque=false
        panel.backgroundColor = .clear
        panel.hasShadow=false
        panel.hidesOnDeactivate=false
        panel.level = .floating
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        panel.contentView=NSHostingView(rootView:Companion(session:session,wardrobe:wardrobe))
        resize(nil)
        observation=session.$bubbleVisible.combineLatest(session.$controlsOpen).removeDuplicates(by:{$0.0==$1.0 && $0.1==$1.1}).sink { [weak self] bubble,controls in
            DispatchQueue.main.async {
                guard let self else {return}
                self.resizeTask?.cancel()
                if bubble || controls {self.fitWidth(expanded:true)} else {
                    let work=DispatchWorkItem { [weak self] in self?.fitWidth(expanded:false)}
                    self.resizeTask=work
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.27,execute:work)
                }
            }
        }
        panel.orderFrontRegardless()
        wardrobeTimer=Timer.scheduledTimer(withTimeInterval:5,repeats:true) { [weak self] _ in
            Task { @MainActor in if let self,!self.session.talking {self.wardrobe.refresh()} }
        }
        icon=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        icon.button?.title="Alice 2.7.1"
        let menu=NSMenu()
        for (name,action) in [("Show or hide Alice",#selector(visibility)),("Toggle hands-free",#selector(mic)),("Show conversation / controls",#selector(controls)),("Show last message",#selector(lastMessage)),("Screen reading permission",#selector(screenPermission)),("Run diagnostics",#selector(diagnostics)),("Stop speaking",#selector(hush)),("Snooze reminders for 30 minutes",#selector(snoozeCare)),("Turn reminders off",#selector(disableCare)),("Turn reminders on",#selector(enableCare)),("Small",#selector(resize(_:))),("Medium",#selector(resize(_:))),("Large",#selector(resize(_:))),("Clear conversation",#selector(clear)),("Quit Alice",#selector(quit))] {
            let item=menu.addItem(withTitle:name,action:action,keyEquivalent:"")
            item.target=self
        }
        let wardrobeItem=NSMenuItem(title:"Outfits",action:nil,keyEquivalent:"")
        let wardrobeMenu=NSMenu(title:"Outfits")
        let auto=wardrobeMenu.addItem(withTitle:"Automatic by time & day",action:#selector(selectOutfit(_:)),keyEquivalent:"")
        auto.target=self
        for outfit in AliceOutfit.allCases {
            let item=wardrobeMenu.addItem(withTitle:outfit.day + " — " + outfit.name,action:#selector(selectOutfit(_:)),keyEquivalent:"")
            item.target=self;item.representedObject=outfit.rawValue
        }
        wardrobeItem.submenu=wardrobeMenu;menu.insertItem(wardrobeItem,at:3)
        icon.menu=menu
        Awareness.noteApp(NSWorkspace.shared.frontmostApplication)
        appObserver=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) {note in
            let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor in Awareness.noteApp(app) }
        }
        session.outfitRequest={ [weak self] request in
            guard let self else {return "My wardrobe is unavailable."}
            switch request {
            case .automatic:self.wardrobe.select(nil);return "Back to my own schedule."
            case .wear(let choice):self.wardrobe.select(choice);return "Changed into "+self.wardrobe.outfit.name+" for fifteen minutes."
            case .current:return "I’m wearing "+self.wardrobe.outfit.name+"."
            }
        }
        session.startReminders()
        session.checkServices()
        session.caption="Alice 2.7.1 ready."
        session.showBubble()
    }
    private func installMainMenu(){
        let main=NSMenu();let root=NSMenuItem();main.addItem(root)
        let appMenu=NSMenu(title:"Alice")
        for (title,selector,key) in [("Show Alice",#selector(controls),"0"),("Hide Alice",#selector(visibility),"h"),("Run diagnostics",#selector(diagnostics),""),("Use Heart voice",#selector(heartVoice),""),("Restore original voice",#selector(originalVoice),""),("Screen reading permission",#selector(screenPermission),""),("Quit Alice",#selector(quit),"q")] {
            let item=appMenu.addItem(withTitle:title,action:selector,keyEquivalent:key);item.target=self
        }
        root.submenu=appMenu;NSApp.mainMenu=main
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        session.setCompanionVisible(true);session.showBubble();panel?.orderFrontRegardless();return true
    }
    private func width(_ h:CGFloat,_ expanded:Bool)->CGFloat {12+max(100,(h-12)*0.29)+(expanded ? 282 : 0)}
    private func fitWidth(expanded:Bool){
        guard let panel else {return}
        let frame=panel.frame
        let w=width(frame.height,expanded)
        guard abs(frame.width-w)>1 else {return}
        let screen=panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? frame
        let x=max(screen.minX,min(screen.maxX-w,frame.maxX-w))
        panel.setFrame(NSRect(x:x,y:frame.minY,width:w,height:frame.height),display:true)
    }
    @objc func resize(_ item:NSMenuItem?){
        guard let screen=(panel.screen ?? NSScreen.main)?.visibleFrame else {return}
        chosenHeight=item?.title=="Small" ? 395 : item?.title=="Large" ? 760 : 555
        let h=min(screen.height,chosenHeight)
        let w=width(h,session.bubbleVisible || session.controlsOpen)
        panel.setFrame(NSRect(x:screen.maxX-w-12,y:screen.minY,width:w,height:h),display:true)
    }
    @objc func selectOutfit(_ item:NSMenuItem){
        wardrobe.select((item.representedObject as? String).flatMap(AliceOutfit.init(rawValue:)))
    }
    @objc func visibility(){if panel.isVisible {session.setCompanionVisible(false);panel.orderOut(nil)} else {session.setCompanionVisible(true);panel.orderFrontRegardless()}}
    @objc func mic(){session.setCompanionVisible(true);panel.orderFrontRegardless();session.toggle()}
    @objc func controls(){session.setCompanionVisible(true);session.controlsOpen=true;session.typing=true;panel.makeKeyAndOrderFront(nil)}
    @objc func diagnostics(){session.diagnostics()}
    @objc func heartVoice(){session.chooseVoice(original:false)}
    @objc func originalVoice(){session.chooseVoice(original:true)}
    @objc func screenPermission(){session.screenPermission()}
    @objc func lastMessage(){session.setCompanionVisible(true);session.showBubble();panel.orderFrontRegardless()}
    @objc func snoozeCare(){session.interrupt();CareReminders(prefs:.standard).snooze(Date())}
    @objc func disableCare(){session.interrupt();CareReminders(prefs:.standard).setEnabled(false)}
    @objc func enableCare(){let care=CareReminders(prefs:.standard);care.setEnabled(true);care.plan(Date())}
    @objc func hush(){session.interrupt()}
    @objc func clear(){session.clear()}
    @objc func quit(){NSApp.terminate(nil)}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if quitting {return .terminateLater}
        quitting=true;session.shutdown();resizeTask?.cancel();wardrobeTimer?.invalidate()
        if let appObserver {NSWorkspace.shared.notificationCenter.removeObserver(appObserver)}
        Task {await session.releaseVoice();sender.reply(toApplicationShouldTerminate:true)}
        return .terminateLater
    }
}
@main struct Launch {
    @MainActor static func main(){
        let app=NSApplication.shared
        let prefs=UserDefaults.standard
        if !prefs.bool(forKey:"migratedDesktopPreferences") {
            let old=prefs.persistentDomain(forName:"com.alice.personal-assistant") ?? [:]
            for (key,value) in old where key=="voiceReplies" || key=="speakFirst" || key.hasPrefix("care.") {
                if prefs.object(forKey:key)==nil {prefs.set(value,forKey:key)}
            }
            prefs.set(true,forKey:"migratedDesktopPreferences")
        }
        let delegate=Desktop()
        app.delegate=delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate){app.run()}
    }
}
