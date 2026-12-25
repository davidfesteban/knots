import SwiftUI

struct Preferences: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @AppStorage("theme") var theme = Theme.beige
    @State private var manage: NotebookGroup?
    @State private var error = ""
    @State private var base = UserDefaults.standard.string(forKey: "base") ?? ""
    @State private var model = UserDefaults.standard.string(forKey: "model") ?? ""
    @State private var key = ""
    @State private var codex = UserDefaults.standard.bool(forKey: "codex")
    @State private var status = "Checking Codex sign-in…"
    var body: some View {
        VStack {
            HStack {
                Text("Settings").font(.title2.bold())
                Spacer()
                Button("Close") { dismiss() }
            }.padding()
            Form {
                Section("Appearance") { ThemePicker() }
                Section("Groups") {
                    ForEach(library.groups) { group in
                        HStack {
                            Button {
                                Task {
                                    await library.select(group)
                                    if let problem = library.problem {
                                        error = problem
                                        library.problem = nil
                                    } else {
                                        dismiss()
                                    }
                                }
                            } label: {
                                HStack {
                                    Image(systemName: group.icon)
                                    VStack(alignment: .leading) {
                                        Text(group.name).fontWeight(.medium)
                                        Text(
                                            group.id == library.defaultID
                                                ? "Default local space" : group.detail
                                        ).font(.caption).foregroundStyle(.secondary)
                                    }
                                    if group.id == library.activeID { Image(systemName: "checkmark") }
                                }
                            }.buttonStyle(.plain)
                            Spacer()
                            Button("Manage") { manage = group }.buttonStyle(.bordered)
                        }
                    }
                    if library.active?.bookmark != nil {
                        Button("Add missing example notes to this folder") {
                            Task {
                                do {
                                    try await library.addExamples()
                                    dismiss()
                                } catch { self.error = error.localizedDescription }
                            }
                        }
                    }
                }
                Section("Writing assistant") {
                    #if os(macOS)
                        Picker("Provider", selection: $codex) {
                            Text("ChatGPT subscription").tag(true)
                            Text("Model API").tag(false)
                        }.pickerStyle(.segmented)
                        if codex {
                            Text(status).font(.callout)
                            Text(
                                "Uses the Codex CLI on this Mac and your ChatGPT allowance. To connect, run codex login in Terminal and choose ChatGPT."
                            ).font(.caption)
                            Button("Check again") { check() }
                        }
                    #else
                        Text(
                            "To use your ChatGPT subscription, choose Copy for ChatGPT in Ask AI and paste into ChatGPT. For in-app replies, connect a model API below."
                        ).font(.caption)
                    #endif
                    if !codex {
                        TextField("OpenAI-compatible base URL ending in /v1", text: $base)
                        TextField("Model ID", text: $model)
                        SecureField("API key (optional)", text: $key)
                        Text(
                            "API usage may incur separate charges. Leave the key blank to use the saved key for this address."
                        ).font(.caption)
                    }
                    Button("Save assistant") {
                        do {
                            if !codex {
                                if !base.isEmpty || !key.isEmpty { _ = try endpoint(base) }
                                if !key.isEmpty { try Vault.set("ai:" + base, key) }
                            }
                            let defaults = UserDefaults.standard
                            defaults.set(base, forKey: "base")
                            defaults.set(model, forKey: "model")
                            defaults.set(codex, forKey: "codex")
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }.formStyle(.grouped).autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
            if !error.isEmpty { Text(error).foregroundStyle(.red).padding() }
        }
        .onChange(of: base) { _, _ in key = "" }
        .sheet(item: $manage) { GroupOptions(group: $0).environmentObject(library) }
        .preferredColorScheme(theme.palette.dark ? .dark : .light).tint(theme.palette.accent)
        .disabled(library.busy).interactiveDismissDisabled(library.busy)
        #if os(macOS)
            .frame(width: 510, height: 620)
            .onChange(of: codex, initial: true) { _, value in if value { check() } }
        #endif
    }
    #if os(macOS)
        func check() {
            Task { status = await Task.detached { Intelligence.subscriptionStatus() }.value }
        }
    #endif
}

struct Assistant: View {
    let page: Page
    @Environment(\.dismiss) var dismiss
    @AppStorage("base") var base = ""
    @AppStorage("model") var model = ""
    @AppStorage("codex") var codex = false
    @State private var prompt = "Summarize this and suggest the next steps."
    @State private var answer = ""
    @State private var waiting = false
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Ask AI", systemImage: "sparkles").font(.title2.bold())
                Spacer()
                Button("Close") { dismiss() }
            }
            Text("Include the entire document “" + page.label + "” with your question.").foregroundStyle(
                .secondary)
            TextField("Ask a question", text: $prompt, axis: .vertical).textFieldStyle(.roundedBorder)
            if codex || (!base.isEmpty && !model.isEmpty) {
                Text(codex ? "ChatGPT subscription via Codex" : model + " · " + base).font(.caption)
                Button(waiting ? "Thinking…" : "Send") {
                    waiting = true
                    Task {
                        defer { waiting = false }
                        do {
                            answer = try await Intelligence.ask(
                                prompt: prompt, source: page.source, base: base, model: model, codex: codex)
                        } catch { answer = error.localizedDescription }
                    }
                }.buttonStyle(.borderedProminent).disabled(waiting || prompt.isEmpty)
            } else {
                Text("Choose a provider in Settings for in-app answers.").font(.caption)
            }
            #if os(iOS)
                HStack {
                    Button(copied ? "Copied" : "Copy for ChatGPT") {
                        UIPasteboard.general.setItems(
                            [["public.utf8-plain-text": prompt + "\n\n" + page.source]],
                            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                        copied = true
                    }
                    if copied { Link("Open ChatGPT", destination: URL(string: "https://chatgpt.com/")!) }
                }
                Text("Paste into ChatGPT within two minutes. Nothing is sent by copying.").font(.caption)
            #endif
            ScrollView {
                Text(answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(24)
            #if os(macOS)
                .frame(width: 510, height: 460)
            #endif
    }
}
