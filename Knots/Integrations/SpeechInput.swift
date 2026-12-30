import AVFoundation
@preconcurrency import Speech

/// Audio buffers delivered by the input tap may be reused. Convert each one into owned,
/// mono samples in the format requested by the on-device recognizer.
@available(iOS 26, macOS 26, *)
final class SpeechInput: @unchecked Sendable {
    private let analyzer: SpeechAnalyzer
    private let converter: AVAudioConverter
    private let stream = AsyncStream<AnalyzerInput>.makeStream()
    private var results: Task<Void, Error>?

    init(transcriber: SpeechTranscriber, input: AVAudioFormat) async throws {
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]),
            let converter = AVAudioConverter(from: input, to: format)
        else { throw Issue.message("This audio format is unavailable. Try a different microphone.") }
        self.converter = converter
        self.analyzer = SpeechAnalyzer(modules: [transcriber])
        converter.primeMethod = .none
        try await analyzer.prepareToAnalyze(in: format)
    }

    func start(
        _ transcriber: SpeechTranscriber, receive: @escaping @MainActor @Sendable (String) -> Void,
        failure: @escaping @MainActor @Sendable (Error) -> Void
    ) async throws {
        results = Task {
            var committed = ""
            do {
                for try await result in transcriber.results {
                    let segment = String(result.text.characters)
                    let space =
                        !committed.isEmpty && segment.first?.isLetter == true
                        && committed.last?.isWhitespace == false
                    let current = committed + (space ? " " : "") + segment
                    if result.isFinal { committed = current }
                    if !current.isEmpty { await receive(current) }
                }
            } catch {
                if !Task.isCancelled { await failure(error) }
                throw error
            }
        }
        try await analyzer.start(inputSequence: stream.stream)
    }

    // Only the serial audio tap calls append. UI calls finish after removing the tap.
    func append(_ buffer: AVAudioPCMBuffer) throws {
        let target = converter.outputFormat
        let capacity = ceil(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 32
        guard buffer.format == converter.inputFormat,
            let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(capacity))
        else { throw Issue.message("The microphone changed. Start recording again.") }
        var error: NSError?
        var supplied = false
        let status = converter.convert(to: output, error: &error) { _, flag in
            if supplied {
                flag.pointee = .noDataNow
                return nil
            }
            supplied = true
            flag.pointee = .haveData
            return buffer
        }
        if let error { throw error }
        guard status != .error else { throw Issue.message("Could not convert microphone audio.") }
        if output.frameLength > 0 { stream.continuation.yield(AnalyzerInput(buffer: output)) }
    }

    func finish() async throws {
        stream.continuation.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await results?.value
    }

    func cancel() {
        stream.continuation.finish()
        results?.cancel()
        Task { await analyzer.cancelAndFinishNow() }
    }
}
