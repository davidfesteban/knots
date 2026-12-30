import AVFoundation
@preconcurrency import Speech
import SwiftUI

@MainActor final class Dictation: ObservableObject {
    enum Phase { case idle, checking, downloading, requesting, listening, finishing }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var problem: String?
    @Published private(set) var languages = [Locale]()
    @Published private(set) var needsDownload = false
    @Published private(set) var downloadProgress: Progress?
    enum Permission { case microphone, speech }
    @Published private(set) var denied: Permission?
    @Published var text = ""
    private let engine = AVAudioEngine()
    private var session = UUID()
    private var work: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var tapped = false
    private var activated = false
    private var prefix = ""
    private var stopRecognition: (() -> Void)?
    private var cancelRecognition: (() -> Void)?
    private var modern = false

    func prepare(_ language: String) async -> String {
        guard phase == .idle else { return language }
        let ticket = session
        phase = .checking
        var options: [Locale] = []
        if #available(macOS 26, iOS 26, *), SpeechTranscriber.isAvailable {
            options = await SpeechTranscriber.supportedLocales
        }
        guard session == ticket else { return language }
        modern = !options.isEmpty
        if !modern {
            options = SFSpeechRecognizer.supportedLocales().filter {
                SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true
            }
        }
        let preferred = ["en_US", "es_ES", "de_DE"]
        languages = options.sorted {
            let a = preferred.firstIndex(of: $0.identifier) ?? preferred.count
            let b = preferred.firstIndex(of: $1.identifier) ?? preferred.count
            return a == b ? Self.name($0) < Self.name($1) : a < b
        }
        let desired = language.isEmpty ? Locale.current : Locale(identifier: language)
        let selected =
            languages.first { $0.identifier == desired.identifier }
            ?? languages.first { $0.language.languageCode == desired.language.languageCode }
            ?? languages.first
        phase = .idle
        guard let selected else {
            problem = "No on-device speech languages are available."
            return ""
        }
        await select(selected.identifier)
        return selected.identifier
    }

    static func name(_ locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    func select(_ language: String) async {
        guard phase == .idle else { return }
        problem = nil
        denied = nil
        if #available(macOS 26, iOS 26, *), modern {
            phase = .checking
            let ticket = session
            let module = SpeechTranscriber(
                locale: Locale(identifier: language), preset: .progressiveTranscription)
            let status = await AssetInventory.status(forModules: [module])
            guard ticket == session else { return }
            needsDownload = status != .installed
            phase = .idle
        }
    }

    func download(_ language: String) {
        guard #available(macOS 26, iOS 26, *), needsDownload, phase == .idle else { return }
        let ticket = UUID()
        session = ticket
        problem = nil
        phase = .downloading
        work = Task {
            do {
                let module = SpeechTranscriber(
                    locale: Locale(identifier: language), preset: .progressiveTranscription)
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                    guard ticket == session else { return }
                    downloadProgress = request.progress
                    try await request.downloadAndInstall()
                }
                guard ticket == session else { return }
                downloadProgress = nil
                phase = .idle
                await select(language)
                if needsDownload { problem = "The language is still being prepared. Try again shortly." }
            } catch {
                if ticket == session { finish("Language download failed. " + error.localizedDescription) }
            }
        }
    }

    func start(_ language: String) {
        guard phase == .idle, !language.isEmpty, !needsDownload else { return }
        problem = nil
        denied = nil
        let ticket = UUID()
        session = ticket
        phase = .requesting
        work = Task { [self] in
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard ticket == session else { return }
            guard allowed else {
                denied = .microphone
                finish("Allow Knots to access the microphone in Privacy & Security.")
                return
            }
            do {
                #if os(iOS)
                    let audio = AVAudioSession.sharedInstance()
                    try audio.setCategory(.record, mode: .measurement)
                    try audio.setActive(true)
                    activated = true
                #endif
                let input = engine.inputNode
                let format = input.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    throw Issue.message("No microphone available. Check the selected sound input.")
                }
                let locale = Locale(identifier: language)
                prefix = text.isEmpty ? "" : text + "\n"
                if #available(macOS 26, iOS 26, *), modern {
                    let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
                    let source = try await SpeechInput(transcriber: module, input: format)
                    guard ticket == session else {
                        source.cancel()
                        return
                    }
                    cancelRecognition = { source.cancel() }
                    let failure: @MainActor @Sendable (Error) -> Void = { [weak self] error in
                        self?.failed(error, ticket: ticket)
                    }
                    try await source.start(
                        module,
                        receive: { [weak self] text in
                            self?.receive(text, ticket: ticket)
                        }, failure: failure)
                    guard ticket == session else {
                        source.cancel()
                        return
                    }
                    stopRecognition = { [weak self] in
                        Task {
                            do {
                                try await source.finish()
                                self?.completed(ticket)
                            } catch { failure(error) }
                        }
                    }
                    input.installTap(onBus: 0, bufferSize: 2048, format: nil) { @Sendable buffer, _ in
                        do { try source.append(buffer) } catch { Task { @MainActor in failure(error) } }
                    }
                } else {
                    try await startLegacy(input, locale: locale, ticket: ticket)
                }
                guard ticket == session else { return }
                tapped = true
                engine.prepare()
                try engine.start()
                phase = .listening
            } catch { failed(error, ticket: ticket) }
        }
    }

    private func startLegacy(_ input: AVAudioInputNode, locale: Locale, ticket: UUID) async throws {
        let permission = await withCheckedContinuation { reply in
            SFSpeechRecognizer.requestAuthorization { reply.resume(returning: $0) }
        }
        guard ticket == session else { return }
        guard permission == .authorized else {
            denied = .speech
            throw Issue.message("Allow Speech Recognition for Knots in Privacy & Security.")
        }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition
        else {
            throw Issue.message("Enable offline dictation for the selected language in Settings.")
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let transcription = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            Task { @MainActor in
                if let transcription { self?.receive(transcription, ticket: ticket) }
                if final { self?.completed(ticket) } else if let error { self?.failed(error, ticket: ticket) }
            }
        }
        stopRecognition = { request.endAudio() }
        cancelRecognition = { [recognizer] in
            task.cancel()
            _ = recognizer
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable samples, _ in
            request.append(samples)
        }
    }

    private func receive(_ value: String, ticket: UUID) {
        if ticket == session && !value.isEmpty { text = prefix + value }
    }

    private func completed(_ ticket: UUID) {
        if ticket == session {
            finish(
                text == prefix || text.isEmpty
                    ? "No speech detected. Check the language and microphone." : nil)
        }
    }

    private func failed(_ error: Error, ticket: UUID) {
        guard ticket == session else { return }
        let issue = error as NSError
        finish("\(issue.localizedDescription) (\(issue.domain) \(issue.code))")
    }

    private func releaseAudio() {
        if tapped {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        #if os(iOS)
            if activated {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                activated = false
            }
        #endif
    }

    func stop() {
        guard phase == .listening else { return }
        phase = .finishing
        releaseAudio()
        stopRecognition?()
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            self?.finish("Dictation took too long to finish. Review the text before saving.")
        }
    }

    func finish(_ message: String? = nil) {
        session = UUID()
        work?.cancel()
        work = nil
        deadline?.cancel()
        downloadProgress?.cancel()
        downloadProgress = nil
        releaseAudio()
        cancelRecognition?()
        cancelRecognition = nil
        stopRecognition = nil
        phase = .idle
        problem = message
    }
}

struct VoiceNote: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @StateObject private var voice = Dictation()
    @State private var title = ""
    @AppStorage("voiceLocale") private var language = ""
    @AppStorage("theme") private var theme = Theme.black

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Text("Voice note").font(.headline)
                Spacer()
                Button("Save") {
                    library.saveTranscript(voice.text, title: title)
                    dismiss()
                }.disabled(library.busy || voice.phase != .idle || voice.text.singleLine.isEmpty)
            }
            TextField("Title", text: $title).textFieldStyle(.plain).font(.title2.bold())
            if !voice.languages.isEmpty {
                HStack {
                    Image(systemName: "globe")
                    Menu {
                        ForEach(voice.languages, id: \.identifier) { locale in
                            Button {
                                language = locale.identifier
                                Task { await voice.select(language) }
                            } label: {
                                if language == locale.identifier {
                                    Label(Dictation.name(locale), systemImage: "checkmark")
                                } else {
                                    Text(Dictation.name(locale))
                                }
                            }
                        }
                    } label: {
                        Text(Dictation.name(Locale(identifier: language)))
                            .lineLimit(1)
                    }.fixedSize(horizontal: false, vertical: true)
                        .disabled(voice.phase != .idle)
                        .accessibilityLabel("Dictation language")
                    Spacer()
                    if voice.phase == .listening {
                        Label("Listening", systemImage: "waveform").foregroundStyle(.red)
                    }
                }
            }
            TextEditor(text: $voice.text).scrollContentBackground(.hidden).padding(8)
                .background(theme.palette.card, in: RoundedRectangle(cornerRadius: 12))
                .disabled(
                    voice.phase == .requesting || voice.phase == .listening || voice.phase == .finishing)
            if let message = voice.problem {
                Text(message).font(.callout).foregroundStyle(theme.palette.warm).textSelection(.enabled)
                if voice.denied != nil {
                    Button("Open Settings") {
                        #if os(macOS)
                            let pane = voice.denied == .microphone ? "Microphone" : "SpeechRecognition"
                            openURL(
                                URL(
                                    string:
                                        "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)"
                                )!)
                        #else
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        #endif
                    }
                }
            }
            Text(
                voice.needsDownload
                    ? "Download Apple’s speech data once to dictate offline in this language."
                    : "On-device dictation. Only the text is saved."
            ).font(.caption).foregroundStyle(theme.palette.muted)
            HStack {
                Spacer()
                switch voice.phase {
                case .idle:
                    if voice.needsDownload {
                        Button {
                            voice.download(language)
                        } label: {
                            Label("Download language", systemImage: "arrow.down.circle")
                        }
                    } else {
                        Button {
                            voice.start(language)
                        } label: {
                            Label("Record", systemImage: "mic.fill")
                        }.disabled(voice.languages.isEmpty)
                    }
                case .listening:
                    Button {
                        voice.stop()
                    } label: {
                        Label("Stop recording", systemImage: "stop.fill")
                    }.tint(.red)
                case .downloading:
                    if let progress = voice.downloadProgress {
                        ProgressView(progress).progressViewStyle(.linear)
                    } else {
                        ProgressView("Preparing download…")
                    }
                    Button("Stop") { voice.finish() }.buttonStyle(.bordered)
                case .checking: ProgressView("Checking languages…")
                case .requesting: ProgressView("Preparing microphone…")
                case .finishing: ProgressView("Finishing transcript…")
                }
                Spacer()
            }.buttonStyle(.borderedProminent).controlSize(.large)
        }.padding(22)
            #if os(macOS)
                .frame(width: 500, height: 485)
            #endif
            .background(Backdrop()).preferredColorScheme(theme.palette.dark ? .dark : .light)
            .interactiveDismissDisabled(voice.phase != .idle || !voice.text.isEmpty)
            .task {
                let selected = await voice.prepare(language)
                if !Task.isCancelled, !selected.isEmpty { language = selected }
            }
            .onDisappear { voice.finish() }
            .onChange(of: phase) { _, value in
                if value == .background && voice.phase != .downloading {
                    voice.finish()
                } else if value == .inactive {
                    voice.stop()
                }
            }
    }
}
