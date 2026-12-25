import AppKit
import Speech
import AVFoundation
import ApplicationServices

@MainActor final class Conversation: ObservableObject {
    @Published var typed=""
    @Published var typing=false
    @Published var caption="Hey." {didSet {refreshBubble()}}
    @Published var bubbleVisible=true
    @Published var hovering=false
    @Published var controlsOpen=false {didSet {if controlsOpen {showBubble()} else {refreshBubble()}}}
    @Published var companionVisible=true
    private var bubbleTask:Task<Void,Never>?
    private var bubbleGeneration=0
    private func refreshBubble(){
        bubbleTask?.cancel()
        bubbleGeneration += 1
        let id=bubbleGeneration
        guard companionVisible else {bubbleVisible=false;return}
        bubbleVisible=true
        guard !checking,!talking,pending.isEmpty,
              !["Connecting","Thinking","Preparing voice","Speaking","Speaking (system voice)"].contains(state) else {return}
        bubbleTask=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(BubbleTiming.seconds(self?.caption ?? "")))} catch {return}
            guard let self,self.bubbleGeneration==id else {return}
            self.bubbleVisible=false
        }
    }
    func showBubble(){refreshBubble()}
    func hideBubble(){bubbleTask?.cancel();bubbleGeneration += 1;bubbleVisible=false}
    func setCompanionVisible(_ visible:Bool){
        companionVisible=visible
        if visible {refreshBubble()} else {controlsOpen=false;typing=false;stop();hideBubble()}
    }

    @Published var transcript=[Turn]()
    @Published var serviceStatus="Checking local AI…"
    @Published var voiceReplies=UserDefaults.standard.object(forKey:"voiceReplies") as? Bool ?? true {
        didSet {UserDefaults.standard.set(voiceReplies,forKey:"voiceReplies");if !voiceReplies && (talking || state=="Preparing voice") {interrupt()}}
    }
    var outfitRequest:((OutfitRequest)->String)?
    private var startup:Task<Void,Never>?
    private var permissionGeneration=0
    private let fallbackSpeech=AVSpeechSynthesizer()
    func checkServices(){
        startup?.cancel()
        serviceStatus="Checking local AI…"
        startup=Task {
            do {await loadVoicePreference();try await Local.ensureReady();try Task.checkCancellation();serviceStatus="Local AI ready"}
            catch {if !Task.isCancelled {serviceStatus="Ollama unavailable · retry"}}
        }
    }
    func diagnostics(){
        guard !checking,!active,turn==nil else {caption="Stop voice before running diagnostics.";return}
        checking=true
        caption="Checking Alice's local services…"
        diagnosticID+=1
        let id=diagnosticID
        Task { [self] in
            let model=await Local.available()
            let mic=AVCaptureDevice.authorizationStatus(for:.audio) == .authorized
            let speech=SFSpeechRecognizer.authorizationStatus() == .authorized && recognizer?.supportsOnDeviceRecognition==true
            let ax=AXIsProcessTrusted()
            let audio=(try? await voice.render("Alice is ready.")) != nil
            guard checking,diagnosticID==id else {return}
            checking=false
            caption="Local AI: "+(model ? "ready":"unavailable")+" · Voice: "+(audio ? "ready":"system fallback")+" · Mic permission: "+(mic ? "yes":"not granted")+" · On-device speech: "+(speech ? "ready":"check settings")+" · Screen access: "+(ax ? "allowed":"not granted")
        }
    }
    func shutdown(){stop();startup?.cancel();careTask?.cancel();permissionCheck?.cancel();bubbleTask?.cancel();diagnostic?.cancel()}
    func releaseVoice() async {await voice.reset()}
    func chooseVoice(original:Bool) {
        guard !active,turn==nil,!checking else {caption="End voice before changing voices.";return}
        UserDefaults.standard.set(original,forKey:"originalVoice")
        checking=true
        Task {
            await voice.selectOriginal(original)
            checking=false
            ask(original ? "Original voice restored. Still me." : "Hey. New voice. Same Alice.",opening:true)
        }
    }
    func loadVoicePreference() async {
        await voice.selectOriginal(UserDefaults.standard.bool(forKey:"originalVoice"))
    }

    @Published var state="Start voice" {didSet {if oldValue != state {refreshBubble()}}}
    @Published var active=false
    @Published var talking=false {didSet {if oldValue != talking {refreshBubble()}}}
    private var engine=AVAudioEngine()
    @Published var meter=0.0
    @Published var inputStatus=""
    @Published var checking=false {didSet {if oldValue != checking {refreshBubble()}}}
    private var watchdog:Task<Void,Never>?
    private var diagnostic:SFSpeechRecognitionTask?
    private var diagnosticID=0
    private let recognizer=SFSpeechRecognizer(locale:Locale(identifier:"en-US"))
    private var player:AVAudioPlayer?
    private var recognition:SFSpeechRecognitionTask?
    private var turn:Task<Void,Never>?
    private var silence:Task<Void,Never>?
    private var serial=0
    private var listeningID=0
    private var pending=""
    private var prior=[Turn]()
    private var pendingUtility:(action:Utility,expires:Date)?
    private var weatherQuestion:Date?
    private let voice=Voice()
    private let persona=(try? String(contentsOf:Bundle.main.resourceURL?.appendingPathComponent("Persona.txt") ?? URL(fileURLWithPath:"Persona.txt"),encoding:.utf8)) ?? "You are Alice."
    private var errors=0
    private var recognitionDeadline:Date?
    @Published private(set) var recognizedTurns=0
    @Published private(set) var recognitionRestarts=0
    private var installed=false
    private var echoUntil=Date.distantPast
    private var spokenText=""
    private var voiceProcessing=false
    private var mouthLevel=0.0
    func level()->Double {
        guard let p=player,p.isPlaying else {
            let target=fallbackSpeech.isSpeaking ? 0.20+0.12*sin(Date().timeIntervalSinceReferenceDate*17):0
            mouthLevel += (target-mouthLevel)*0.36
            return mouthLevel
        }
        p.updateMeters()
        let target=pow(max(0,min(1,(Double(p.averagePower(forChannel:0))+45)/36)),1.25)
        mouthLevel += (target-mouthLevel)*(target>mouthLevel ? 0.56 : 0.27)
        return mouthLevel
    }
    func interrupt(keepRecognition:Bool=false){
        let wasSpeaking=talking
        if !keepRecognition {resetDictation()}
        silence?.cancel();pending=""
        serial += 1
        turn?.cancel()
        turn=nil
        player?.stop()
        fallbackSpeech.stopSpeaking(at:.immediate)
        player=nil
        talking=false
        echoUntil=wasSpeaking && !keepRecognition ? Date().addingTimeInterval(0.55):Date.distantPast
        state=active ? "Listening" : "Start voice"
    }
    private var permissionCheck:Task<Void,Never>?
    func screenPermission(){
        if AXIsProcessTrusted() {caption="Screen reading is available. Select a window and ask me to summarize it.";return}
        caption="Grant Alice Accessibility access in System Settings, then select a window and ask by voice."
        _=NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func connectBrave(){
        permissionCheck?.cancel()
        interrupt()
        let token=serial
        NSApp.activate(ignoringOtherApps:true)
        permissionCheck=Task {
            try? await Task.sleep(for:.milliseconds(350))
            guard !Task.isCancelled,serial==token,!active else {return}
            if MusicPlayer.authorized(prompt:false) {caption="Brave control approved.";return}
            guard NSRunningApplication.runningApplications(withBundleIdentifier:"com.brave.Browser").first != nil else {
                caption="Open Brave, then click Connect Brave."
                return
            }
            caption="Requesting permission to control Brave."
            let status=await Task.detached {MusicPlayer.requestBraveAutomation()}.value
            guard !Task.isCancelled,serial==token,!active else {return}
            guard status==noErr else {
                caption="Brave automation unavailable (\(status)). Check Privacy & Security → Automation → Alice."
                return
            }
            if MusicPlayer.authorized(prompt:true) {caption="Brave control approved.";return}
            caption="Brave automation approved. Waiting for access to the player buttons."
            for _ in 0..<30 {
                try? await Task.sleep(for:.seconds(1))
                guard !Task.isCancelled,serial==token,!active else {return}
                if MusicPlayer.authorized(prompt:false) {caption="Brave control approved.";return}
            }
            caption="Brave automation approved, but player buttons are still inaccessible."
        }
    }
    func clear(){stop();Track.reset();source=nil;prior=[];transcript=[];caption="Hey."}
    @Published var source:URL?
    @Published var speakFirst=UserDefaults.standard.bool(forKey:"speakFirst") {
        didSet {
            UserDefaults.standard.set(speakFirst,forKey:"speakFirst")
            schedule()
        }
    }
    private let care=CareReminders(prefs:.standard)
    private var careTask:Task<Void,Never>?
    func startReminders(){
        careTask?.cancel()
        careTask=Task { [weak self] in
            while !Task.isCancelled {
                do {try await Task.sleep(for:.seconds(30))} catch {return}
                self?.checkReminder()
            }
        }
    }
    private func checkReminder(){
        let now=Date()
        guard companionVisible,care.enabled,turn==nil,!talking,!checking,!controlsOpen,!typing,pending.isEmpty,
              now.timeIntervalSince(lastActivity)>90,now.timeIntervalSince(lastComment)>900,
              NSWorkspace.shared.frontmostApplication != nil else {return}
        let name=Awareness.app.lowercased()
        let busy=["zoom","facetime","teams","meet","webex","keynote"].contains(where:name.contains)
        let idle=[CGEventType.keyDown,.mouseMoved,.leftMouseDown,.scrollWheel].map{CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:$0)}.min() ?? 999
        guard let kind=care.due(now,idle:idle,busy:busy) else {return}
        lastComment=now
        ask(kind.line,opening:true,reminder:kind)
    }
    private func careCommand(_ words:String)->String? {
        switch words {
        case "stop reminders","turn off reminders","disable reminders":care.setEnabled(false);return "Tea, water and break reminders are off."
        case "start reminders","turn on reminders","enable reminders":care.setEnabled(true);care.plan(Date());return "Reminders are on."
        case "snooze reminders","snooze","remind me later":care.snooze(Date());return "No reminders for half an hour."
        case "test reminder","test water reminder":return CareReminders.Kind.water.line
        case "test tea reminder":return CareReminders.Kind.tea.line
        case "test break reminder":return CareReminders.Kind.rest.line
        case "reminder status","are reminders on":return care.enabled ? "Reminders are on, from eight in the morning to ten at night." : "Reminders are off."
        default:return nil
        }
    }
    private var initiative:Task<Void,Never>?
    private var lastComment=Date.distantPast
    private var lastActivity=Date.distantPast
    private func schedule(){
        initiative?.cancel()
        guard active,installed,speakFirst else {return}
        let start=serial
        initiative=Task {
            var opening=true
            var previous=""
            while active && speakFirst {
                do {try await Task.sleep(for:.seconds(opening ? 3 : 15))} catch {return}
                let name=Awareness.app
                let first=opening && serial==start
                let changed=name != previous
                opening=false
                previous=name
                guard companionVisible,active,speakFirst,turn==nil,!talking,pending.isEmpty,!typing,
                    Date().timeIntervalSince(lastComment)>1800,
                    Date().timeIntervalSince(lastActivity)>10 else {continue}
                let hour=Calendar.current.component(.hour,from:Date())
                guard (8..<22).contains(hour),first || changed else {continue}
                guard let line=Awareness.suggestion(name) ?? (first ? AliceMood.scheduled().greeting : nil) else {continue}
                lastComment=Date()
                ask(line,opening:true)
            }
        }
    }
    func stop(){
        pendingUtility=nil;weatherQuestion=nil
        permissionGeneration += 1
        diagnosticID += 1;diagnostic?.cancel();diagnostic=nil;checking=false
        permissionCheck?.cancel()
        initiative?.cancel()
        watchdog?.cancel()
        meter=0
        inputStatus=""
        active=false
        interrupt()
        silence?.cancel()
        listeningID += 1
        resetDictation()
        feed.disable()
        engine.stop()
        if installed {engine.inputNode.removeTap(onBus:0);installed=false}
        pending=""
    }
    func toggle(){
        guard !checking else {return}
        if active {stop();caption="Voice off.";return}
        interrupt()
        active=true
        permissionGeneration += 1
        let generation=permissionGeneration
        state="Connecting"
        errors=0
        recognizedTurns=0;recognitionRestarts=0
        Task {
            let ok=await AVCaptureDevice.requestAccess(for:.audio)
            let speech:SFSpeechRecognizerAuthorizationStatus=await withCheckedContinuation { c in
                SFSpeechRecognizer.requestAuthorization {c.resume(returning:$0)}
            }
            guard active,!installed,generation==permissionGeneration else {return}
            guard ok,speech == .authorized else {stop();caption="Allow Microphone and Speech Recognition for Alice in Privacy & Security.";return}
            guard recognizer?.supportsOnDeviceRecognition == true, recognizer?.isAvailable == true else {stop();caption="On-device English dictation is unavailable.";return}
            do {
                do {try startInput(processing:false)} catch {try startInput(processing:true)}
                caption="Say something."
                schedule()
                await loadVoicePreference();try? await voice.prepare()
            } catch { stop();caption="Microphone failed. " + error.localizedDescription }
        }
    }
    private func startInput(processing:Bool,recoveryAllowed:Bool=true) throws {
        watchdog?.cancel()
        resetDictation()
        feed.disable()
        engine.stop()
        if installed {engine.inputNode.removeTap(onBus:0);installed=false}
        engine=AVAudioEngine()
        voiceProcessing=processing
        let node=engine.inputNode
        if processing {try node.setVoiceProcessingEnabled(true)}
        let format=node.outputFormat(forBus:0)
        guard format.sampleRate>0,format.channelCount>0 else {throw URLError(.resourceUnavailable)}
        let sink=feed
        sink.configure(rate:format.sampleRate)
        node.installTap(onBus:0,bufferSize:1024,format:format){ buffer,_ in sink.append(buffer) }
        installed=true
        engine.prepare()
        try engine.start()
        state="Listening"
        inputStatus="Checking mic"
        watchdog=Task { [weak self] in
            var quiet=0,health=MicWatchdog()
            while !Task.isCancelled {
                do {try await Task.sleep(for:.milliseconds(150))} catch {return}
                guard let self,self.active else {return}
                let sample=self.feed.sample()
                let count=sample.packets,peak=sample.peak
                self.meter=min(1,sqrt(Double(peak)*5))
                let recover=health.needsRecovery(frames:count)
                quiet=peak<0.00001 ? quiet+1 : 0
                self.inputStatus=health.missing>6 ? "No mic frames" : quiet>18 ? "Silent mic · check Sound input" : self.recognitionDeadline != nil ? "Transcribing…" : sample.recording ? "Hearing speech…" : "Mic connected"
                // Recording is continuous but bounded and only in RAM. During
                // playback, keep a clip only for an explicitly addressed interruption.
                if self.recognitionDeadline == nil,let clip=sample.clip {
                    self.transcribe(clip)
                } else if let deadline=self.recognitionDeadline,Date()>deadline {
                    self.recognitionRestarts+=1
                    self.resetDictation()
                    self.caption="Didn't get a transcript. Try again."
                }
                if recover {
                    if !recoveryAllowed {
                        self.stop()
                        self.caption="No microphone frames received. Check System Settings → Sound → Input and choose your MacBook microphone."
                    } else {
                        do {try self.startInput(processing:!processing,recoveryAllowed:false);self.schedule()}
                        catch {self.stop();self.caption=error.localizedDescription}
                    }
                    return
                }
            }
        }
    }
    func testSpeech(){
        guard !active,!checking,turn==nil else {return}
        checking=true
        diagnosticID+=1
        let id=diagnosticID
        caption="Testing local speech…"
        Task { [self] in
            do {
                let auth:SFSpeechRecognizerAuthorizationStatus=await withCheckedContinuation { c in
                    SFSpeechRecognizer.requestAuthorization {c.resume(returning:$0)}
                }
                guard diagnosticID==id,checking else {return}
                guard auth == .authorized,let recognizer,recognizer.supportsOnDeviceRecognition else {
                    checking=false;caption="Check Speech Recognition permission and English dictation.";return
                }
                let data=try await voice.render("Hello Alice, what time is it?")
                guard diagnosticID==id,checking else {return}
                let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
                try data.write(to:url)
                defer {try? FileManager.default.removeItem(at:url)}
                let file=try AVAudioFile(forReading:url)
                guard let buffer=AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length)) else {throw URLError(.cannotDecodeRawData)}
                try file.read(into:buffer)
                let r=SFSpeechAudioBufferRecognitionRequest()
                r.requiresOnDeviceRecognition=true
                r.shouldReportPartialResults=false
                diagnostic=recognizer.recognitionTask(with:r){ [weak self] result,error in
                    let text=result?.bestTranscription.formattedString ?? ""
                    guard result?.isFinal==true || error != nil else {return}
                    Task { @MainActor in
                        guard let self,self.checking,self.diagnosticID==id else {return}
                        self.checking=false
                        self.caption=text.isEmpty ? "Speech test failed. "+(error?.localizedDescription ?? "") : "Test audio heard: "+text
                        self.diagnostic=nil
                    }
                }
                r.append(buffer)
                r.endAudio()
                try await Task.sleep(for:.seconds(12))
                if checking,diagnosticID==id {diagnostic?.cancel();checking=false;caption="Speech test timed out."}
            } catch {if diagnosticID==id {checking=false;caption=error.localizedDescription}}
        }
    }
    private let feed=Feed()
    private func resetDictation() {
        listeningID += 1
        recognition?.cancel()
        recognition=nil
        recognitionDeadline=nil
        feed.clear()
    }
    private func transcribe(_ clip:CapturedSpeech) {
        guard active, recognitionDeadline==nil, let recognizer else {return}
        listeningID+=1
        let id=listeningID
        let overlap=talking || Date()<echoUntil
        let reply=spokenText
        let audio=clip.normalized()
        guard !audio.isEmpty,let format=AVAudioFormat(standardFormatWithSampleRate:24000,channels:1),
              let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(audio.count)),
              let destination=buffer.floatChannelData?[0] else {return}
        buffer.frameLength=AVAudioFrameCount(audio.count)
        audio.withUnsafeBufferPointer { if let base=$0.baseAddress {destination.update(from:base,count:audio.count)} }
        let r=SFSpeechAudioBufferRecognitionRequest()
        r.requiresOnDeviceRecognition=true
        r.shouldReportPartialResults=false
        r.contextualStrings=["Alice","DaVinci Resolve"]
        recognitionDeadline=Date().addingTimeInterval(7)
        inputStatus="Transcribing…"
        recognition=recognizer.recognitionTask(with:r) { [weak self] result,error in
            guard result?.isFinal==true || error != nil else {return}
            let text=result?.bestTranscription.formattedString ?? ""
            Task { @MainActor in
                guard let self,self.active,self.listeningID==id else {return}
                self.recognition=nil
                self.recognitionDeadline=nil
                if text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    if !overlap {
                        self.recognitionRestarts+=1
                        self.caption="Heard audio, but couldn't make out the words."
                    }
                    return
                }
                if overlap && !Flow.interrupt(text,reply:reply,allowCorrection:true) {return}
                self.recognizedTurns+=1
                self.feed.clear()
                self.ask(text)
            }
        }
        r.append(buffer)
        r.endAudio()
    }
    func hear(_ text:String){
        guard text != pending else {return}
        if talking || Date()<echoUntil {
            guard Flow.interrupt(text,reply:spokenText.isEmpty ? caption:spokenText,allowCorrection:voiceProcessing) else {return}
        }
        // Browser output can remain active even during silence. Never gate user speech on it.
        if turn != nil || talking {
            // Don't restart recognition here: its partial result may just be the
            // opening words of an interruption. Keep the same recognition task.
            interrupt(keepRecognition:true)
        }
        pending=text
        lastActivity=Date()
        source=nil
        caption=text
        silence?.cancel()
        let pause=Flow.delay(text)
        silence=Task {
            do {try await Task.sleep(for:.milliseconds(pause))} catch {return}
            commit()
        }
    }
    func commit(){
        silence?.cancel()
        let text=pending
        pending=""
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {return}
        if active {recognizedTurns+=1}
        ask(text)
    }
    private func playChunk(_ audio:Data) async throws {
        try Task.checkCancellation()
        let p=try AVAudioPlayer(data:audio)
        p.isMeteringEnabled=true
        player=p
        guard p.play() else {throw URLError(.cannotDecodeRawData)}
        while p.isPlaying {try await Task.sleep(for:.milliseconds(20))}
        try Task.checkCancellation()
    }
    private func speakFallback(_ text:String) async throws {
        try Task.checkCancellation()
        let utterance=AVSpeechUtterance(string:text)
        utterance.voice=AVSpeechSynthesisVoice(language:"en-US")
        utterance.rate=AVSpeechUtteranceDefaultSpeechRate
        fallbackSpeech.speak(utterance)
        while fallbackSpeech.isSpeaking {try await Task.sleep(for:.milliseconds(50))}
        try Task.checkCancellation()
    }
    func ask(_ text:String,opening:Bool=false,reminder:CareReminders.Kind?=nil){
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        if !opening,let command=SessionCommand.parse(text) {
            if command == .stopListening {stop();caption="Voice off."} else {interrupt();caption="Okay."}
            return
        }
        interrupt()
        let n=serial
        source=nil
        lastActivity=Date()
        state="Thinking"
        caption=text
        let user=Turn(role:"user",content:text)
        if !opening {transcript=Array((transcript+[user]).suffix(60))}
        turn=Task {
            defer {if n==serial {turn=nil;talking=false;player=nil;state=active ? "Listening":"Start voice";refreshBubble()}}
            do {
                try Task.checkCancellation()
                let result:Awareness?
                let words=Awareness.words(text).replacingOccurrences(of:#"^(?:so |okay |ok )"#,with:"",options:.regularExpression)
                var memoryTurn=false
                let requestedUtility=Utility.parse(text)
                let confirmation=pendingUtility
                let waitingForCity=weatherQuestion.map{Date().timeIntervalSince($0)<45} ?? false
                if !opening {pendingUtility=nil;weatherQuestion=nil}
                if opening {result=Awareness(line:text)}
                else if let confirmation,Date()<confirmation.expires,confirmation.action.acceptsConfirmation(text) {
                    result=Awareness(line:await confirmation.action.run())
                } else if words=="confirm" || words.hasPrefix("confirm wifi") || words.hasPrefix("confirm wi fi") || words.hasPrefix("confirm bluetooth") {result=Awareness(line:"No matching pending change. Ask again.")}
                else if ["help","what can you do","show commands"].contains(words) {result=Awareness(line:"Try asking me to open Calculator, check the time, look up a topic, remember your next shoot, check battery, set volume, read this window, or test a water reminder. I can draft replies from text you provide; I cannot send messages.")}
                else if let request=OutfitRequest.parse(text),let outfitRequest {result=Awareness(line:outfitRequest(request))}
                else if ["how are you","how are you doing","how s it going","what s your mood","what is your mood","how are you feeling"].contains(Awareness.questionWords(text)) {result=Awareness(line:AliceMood.scheduled().response)}
                else if let clock=Awareness.clockReply(text) {result=Awareness(line:clock)}
                else if Flow.incomplete(text) {result=Awareness(line:"I didn't catch the whole request.")}
                else if ScreenReader.asked(text) {
                    let (status,content)=await ScreenReader.snapshot()
                    if let content {
                        do {
                            let summary=try await Local.answerScreen(content,context:status)
                            result=Awareness(line:summary)
                        } catch {result=Awareness(line:status+". I couldn't summarize it locally.")}
                    } else {result=Awareness(line:status)}
                } else if let command=DailyAction.parse(text) {result=await command.run()}
                else if let response=careCommand(words) {result=Awareness(line:response)}
                else if ["who am i","what s my name","what is my name","do you know my name"].contains(words) {
                    result=Awareness(line:Memory().handle("what is my name") ?? "I don't have your name saved. Say remember my name is followed by your name.")
                } else if ["when is my birthday","what is my birthday","what s my birthday","when s my birthday","do you remember my birthday"].contains(words) {
                    result=Awareness(line:Memory().handle("what is my birthday") ?? "I don't have your birthday saved.")
                } else if let response=Memory().handle(text) {
                    memoryTurn=true
                    if words.hasPrefix("forget my ") || words.hasPrefix("remember ") {prior=[]}
                    result=Awareness(line:response)
                }
                else if Track.inContext && ["change it","i don t like it change it","something else","another one","play another one"].contains(words) {
                    result=Awareness(line:await MacAction.player(.next).run())
                } else if Track.inContext && ["party","party songs","party music"].contains(words) {
                    result=Awareness(line:await Track.play("party"))
                } else if ["it s not playing","it s not playing right now","but it s not playing right now","nothing is playing","it is not playing"].contains(words) {
                    result=Awareness(line:"I can't confirm playback. I won't claim it's playing.")
                } else if let action=MacAction.parse(text) {result=Awareness(line:await action.run())}
                else if let utility=requestedUtility,utility != .unsupported {
                    if let confirmation=utility.confirmation {
                        pendingUtility=(utility,Date().addingTimeInterval(30))
                        result=Awareness(line:"\(confirmation). Say the device and desired state again within thirty seconds. \(confirmation.contains("wifi off") ? "This will disconnect your internet.":"")")
                    } else {result=Awareness(line:await utility.run())}
                }
                else if words.range(of:#"^(?:(?:can|could|would) you )?(?:please )?(?:read|send|reply|check|summarize|respond)\b.*\b(?:whatsapp|emails?|mail|messages|instagram|social media)\b"#,options:.regularExpression) != nil {result=Awareness(line:"I can open the app, but I can't read or send your messages yet. Paste the message here and I can help draft a reply.")}
                else if let weather=await WeatherLookup.fetch(text,defaultCity:(try? Memory().read())?["weather city"]) {
                    if WeatherLookup.city(text)=="",(try? Memory().read())?["weather city"]==nil {weatherQuestion=Date()}
                    result=weather
                } else if waitingForCity,words.range(of:#"^[a-z]{2,}(?: [a-z]{2,}){0,3}$"#,options:.regularExpression) != nil,SmallTalk.reply(text)==nil,requestedUtility==nil {
                    result=await WeatherLookup.fetch("weather in "+words,defaultCity:nil)
                }
                else if requestedUtility == .unsupported {result=Awareness(line:"I can't run that command yet. I won't pretend I did.")}
                else if let line=SmallTalk.reply(text) {result=Awareness(line:line)}
                else if CommandWords.normalize(text).range(of:#"^(?:open|launch|close|quit|exit|switch|turn|enable|disable|set|play|pause|stop|resume|restart|install|delete|send|read|run|click|press|scroll|minimize|maximize|move)\b"#,options:.regularExpression) != nil {
                    result=Awareness(line:"I don't have a control for that yet. No action taken.")
                }
                else {result=await Awareness.lookup(text)}
                try Task.checkCancellation()
                let reply:String
                if let result {
                    source=result.source
                    reply=result.line
                } else {
                    reply=try await Local.answer(prior+[user],persona:persona+" Current time-of-day conversational style: "+AliceMood.scheduled().direction+" This is a simulated tone, not a claim of real emotions. Adapt to the user: be kind if they are struggling, and stay factual about actions. "+Memory().context(text)+" Frontmost app name only: "+Awareness.app)
                    try Task.checkCancellation()
                    serviceStatus="Local AI ready"
                }
                try Task.checkCancellation()
                caption=reply
                transcript=Array((transcript+[Turn(role:"assistant",content:reply)]).suffix(60))
                if !opening && !memoryTurn && (result==nil || Awareness.clockReply(text) != nil || SmallTalk.reply(text) != nil) {prior=Array((prior+[user,Turn(role:"assistant",content:reply)]).suffix(8))}
                if let reminder {care.record(reminder,at:Date())}
                guard voiceReplies else {return}
                state="Preparing voice"
                let parts=Flow.parts(reply)
                for part in parts {
                    try Task.checkCancellation()
                    do {
                        let audio=try await voice.render(part)
                        try Task.checkCancellation()
                        feed.clear()
                        spokenText=part
                        talking=true;state="Speaking"
                        try await playChunk(audio)
                    } catch {
                        try Task.checkCancellation()
                        feed.clear()
                        spokenText=part
                        talking=true;state="Speaking (system voice)"
                        try await speakFallback(part)
                    }
                }
                if active {
                    talking=false
                    state="Listening"
                    echoUntil=Date().addingTimeInterval(0.65)
                    feed.clear()
                }
            } catch {
                if !Task.isCancelled {
                    if state=="Thinking" {
                        serviceStatus="Local AI unavailable · retry"
                        caption="Local AI didn't respond. Check Ollama, then retry. Mac commands still work."
                    } else {caption += " (Audio unavailable.)"}
                }
            }
        }
    }
}
