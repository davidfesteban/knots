import SwiftUI

struct ProviderPicker: View {
    let title: LocalizedStringKey
    @Binding var selection: WritingService.Provider

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(WritingService.Provider.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
    }
}

struct Assistant: View {
    private let writing: WritingService
    @ObservedObject private var local: LocalModel
    @State private var generation: Task<Void, Never>?
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @AppStorage("theme") var theme = Theme.black
    @State private var page: Page
    @State private var group: UUID?
    @State private var provider: WritingService.Provider
    @State private var prompt = "Improve clarity while keeping my tone."
    @State private var draft = ""
    @State private var error = ""
    @State private var waiting = false
    @State private var localModels: [String] = []
    @State private var localModel = ""
    @State private var reviewing = false
    @State private var showOriginal = false

    init(page: Page, group: UUID?, writing: WritingService, provider: WritingService.Provider) {
        self.writing = writing
        _local = ObservedObject(wrappedValue: writing.local)
        _page = State(initialValue: page)
        _group = State(initialValue: group)
        _provider = State(initialValue: provider)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Edit with AI", systemImage: "sparkles").font(.title2.bold())
                Spacer()
                Button("Close") { dismiss() }
            }
            Text(page.label).font(.headline).lineLimit(1)
            if reviewing {
                reviewPanel
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ProviderPicker(title: "Provider", selection: $provider)
                            .pickerStyle(.menu).disabled(waiting)
                        if provider != .embedded { ModelDownload(local: local) }
                        providerDetails
                        TextField("Describe your edit", text: $prompt, axis: .vertical).textFieldStyle(
                            .roundedBorder)
                        generate
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red).font(.callout) }
        }.padding(22)
            #if os(macOS)
                .frame(width: 530, height: 545)
            #endif
            .background(Backdrop()).preferredColorScheme(theme.palette.dark ? .dark : .light)
            .onDisappear { generation?.cancel() }
            .onChange(of: provider) { _, _ in
                error = ""
            }
    }

    @ViewBuilder private var reviewPanel: some View {
        Picker("Review", selection: $showOriginal) {
            Text("Original").tag(true)
            Text("Proposed edit").tag(false)
        }.pickerStyle(.segmented)
        if showOriginal {
            ScrollView {
                Text(verbatim: page.source).frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        } else {
            TextEditor(text: $draft).scrollContentBackground(.hidden).font(.body.monospaced())
                .padding(8).background(theme.palette.card, in: RoundedRectangle(cornerRadius: 12))
        }
        HStack {
            Button("Discard") {
                reviewing = false
                error = ""
                draft = ""
            }
            Spacer()
            Button("Apply edit") {
                do {
                    try library.applyEdit(draft, original: page, group: group)
                    dismiss()
                } catch { self.error = error.localizedDescription }
            }.buttonStyle(.borderedProminent).disabled(
                showOriginal || draft == page.source || draft.isEmpty)
        }
    }

    @ViewBuilder private var providerDetails: some View {
        switch provider {
        case .embedded: ModelControls(local: local)
        case .device:
            Text(WritingService.deviceUnavailable ?? "The document is processed on this device.").font(
                .callout)
        #if os(macOS)
            case .sushi:
                Text("Connect to Sushi on this Mac. Only the selected model receives this document.").font(
                    .callout)
                if !localModels.isEmpty {
                    Picker("Model", selection: $localModel) {
                        ForEach(localModels, id: \.self) { Text($0).tag($0) }
                    }
                }
                Button("Refresh local models") { Task { await loadModels() } }.task { await loadModels() }
        #endif
        }
    }

    private var generate: some View {
        Button(waiting ? "Preparing edit…" : "Preview edit") {
            waiting = true
            error = ""
            generation = Task {
                defer { waiting = false }
                do {
                    let result = try await writing.generate(
                        prompt, document: page.source, provider: provider, model: localModel)
                    try Task.checkCancellation()
                    review(result)
                } catch { self.error = error.localizedDescription }
            }
        }.buttonStyle(.borderedProminent).disabled(
            waiting || prompt.isEmpty || !ready
        )
    }

    private var ready: Bool {
        switch provider {
        case .embedded: return local.installed && LocalModel.supported && !local.generating
        case .device: return WritingService.deviceUnavailable == nil
        #if os(macOS)
            case .sushi: return !localModel.isEmpty
        #endif
        }
    }

    private func review(_ source: String) {
        draft = source
        showOriginal = false
        reviewing = true
        error = ""
    }

    #if os(macOS)
        private func loadModels() async {
            do {
                localModels = try await writing.sushi.models()
                if !localModels.contains(localModel) { localModel = localModels.first ?? "" }
                error = localModels.isEmpty ? "Load a model in Sushi." : ""
            } catch { if provider == .sushi { self.error = "Sushi is unavailable on this Mac." } }
        }
    #endif
}

struct ModelControls: View {
    @ObservedObject var local: LocalModel
    @State private var confirmRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Qwen 2.5 · 1.5B · 4-bit").font(.headline)
            if !LocalModel.supported {
                Text("Requires Apple silicon with at least 6 GB of memory and a compatible GPU.")
            } else if local.progress != nil {
                ModelDownload(local: local)
            } else if local.installed {
                Text("Ready offline. Short documents stay on this device.")
                Button("Remove model", role: .destructive) { confirmRemoval = true }
                    .disabled(local.generating)
                    .confirmationDialog("Remove Qwen from this device?", isPresented: $confirmRemoval) {
                        Button("Remove model", role: .destructive) { local.remove() }
                    }
            } else {
                Text(
                    "Download once from Hugging Face to edit short documents offline. Your notes stay on this device."
                )
                Button("Download Qwen · 877 MB") { local.install() }.buttonStyle(.bordered)
            }
            if let error = local.error { Text(error).foregroundStyle(.red) }
        }.font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}

/// Reuse the same observable download in Settings, the editor and the main window.
struct ModelDownload: View {
    @ObservedObject var local: LocalModel
    var compact = false

    var body: some View {
        if let value = local.progress {
            let percent = value.formatted(.percent.precision(.fractionLength(0)))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(value >= 1 ? "Checking Qwen…" : "Downloading Qwen")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 4)
                    Text(percent).font(.subheadline.monospacedDigit())
                    Button {
                        local.cancel()
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                    }.buttonStyle(.plain).accessibilityLabel("Cancel Qwen download")
                }
                ProgressView(value: value).progressViewStyle(.linear)
                    .accessibilityLabel("Qwen download").accessibilityValue(percent)
                if !compact {
                    let bytes = Int64(value * Double(ModelFiles.totalBytes))
                    Text(
                        bytes.formatted(.byteCount(style: .file)) + " of "
                            + ModelFiles.totalBytes.formatted(.byteCount(style: .file))
                    )
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(compact ? 11 : 0)
            .frame(maxWidth: compact ? 390 : .infinity)
            .background { if compact { RoundedRectangle(cornerRadius: 16).fill(.regularMaterial) } }
            .padding(.horizontal, compact ? 12 : 0)
        }
    }
}
