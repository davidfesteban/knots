import AVFoundation
@preconcurrency import Speech
import SwiftUI

@MainActor final class Dictation: ObservableObject {
    enum Phase { case idle, requesting, listening, finishing }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var problem: String?
    @Published var text = ""
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var session = UUID()
    private var deadline: Task<Void, Never>?
    private var tapped = false
    private var activated = false
    private var prefix = ""

    func start() async {
        guard phase == .idle else { return }
        problem = nil
        guard let recognizer = SFSpeechRecognizer(locale: .current), recognizer.supportsOnDeviceRecognition
        else {
            problem =
                "Offline dictation is unavailable for this language. Check your device’s dictation settings."
            return
        }
        let ticket = UUID()
        session = ticket
        phase = .requesting
        let permission = await withCheckedContinuation { reply in
            SFSpeechRecognizer.requestAuthorization { reply.resume(returning: $0) }
        }
        guard ticket == session else { return }
        guard permission == .authorized, await AVCaptureDevice.requestAccess(for: .audio) else {
            finish("Enable Microphone and Speech Recognition access in Settings to dictate.")
            return
        }
        guard ticket == session else { return }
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
                throw Issue.message("No microphone is available.")
            }
            let buffer = SFSpeechAudioBufferRecognitionRequest()
            buffer.requiresOnDeviceRecognition = true
            buffer.shouldReportPartialResults = true
            buffer.addsPunctuation = true
            request = buffer
            prefix = text.isEmpty ? "" : text + "\n"
            task = recognizer.recognitionTask(with: buffer) { [weak self] result, error in
                let transcript = result?.bestTranscription.formattedString
                let final = result?.isFinal == true
                Task { @MainActor in
                    guard let self, self.session == ticket else { return }
                    if let transcript, !transcript.isEmpty { self.text = self.prefix + transcript }
                    if final || error != nil {
                        self.finish(final ? nil : "Offline dictation stopped. Check the text before saving.")
                    }
                }
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable samples, _ in
                buffer.append(samples)
            }
            tapped = true
            engine.prepare()
            try engine.start()
            phase = .listening
        } catch { finish(error.localizedDescription) }
    }

    private func releaseAudio() {
        if tapped {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        request?.endAudio()
        request = nil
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
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.finish()
        }
    }

    func finish(_ message: String? = nil) {
        session = UUID()
        deadline?.cancel()
        releaseAudio()
        task?.cancel()
        task = nil
        phase = .idle
        problem = message
    }
}

struct VoiceNote: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var voice = Dictation()
    @State private var title = ""
    @AppStorage("theme") private var theme = Theme.black

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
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
            Text("Dictation stays on this device. Only the text is saved to your group.").font(.callout)
                .foregroundStyle(theme.palette.muted)
            TextEditor(text: $voice.text).scrollContentBackground(.hidden).padding(8)
                .background(theme.palette.card, in: RoundedRectangle(cornerRadius: 12))
                .disabled(voice.phase != .idle)
            if let message = voice.problem { Text(message).foregroundStyle(theme.palette.warm) }
            HStack {
                Spacer()
                switch voice.phase {
                case .idle:
                    Button {
                        Task { await voice.start() }
                    } label: {
                        Label("Record", systemImage: "mic.fill")
                    }
                case .listening:
                    Button {
                        voice.stop()
                    } label: {
                        Label("Stop recording", systemImage: "stop.fill")
                    }
                    .tint(.red)
                case .requesting, .finishing: ProgressView()
                }
                Spacer()
            }.buttonStyle(.borderedProminent).controlSize(.large)
        }.padding(22)
            #if os(macOS)
                .frame(width: 480, height: 440)
            #endif
            .background(Backdrop()).preferredColorScheme(theme.palette.dark ? .dark : .light)
            .interactiveDismissDisabled(voice.phase != .idle || !voice.text.isEmpty)
            .onDisappear { voice.finish() }
            .onChange(of: phase) { _, value in
                if value == .background { voice.finish() } else if value == .inactive { voice.stop() }
            }
    }
}
