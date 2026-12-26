import SwiftUI

struct Preferences: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @AppStorage("theme") var theme = Theme.black
    @State private var manage: NotebookGroup?
    @State private var error = ""
    @State private var base = UserDefaults.standard.string(forKey: "base") ?? ""
    @State private var model = UserDefaults.standard.string(forKey: "model") ?? ""
    @State private var key = ""
    @State private var provider = Assistant.Provider.preferred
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
                    Picker("Default provider", selection: $provider) {
                        Assistant.providerOptions
                    }.pickerStyle(.menu)
                    #if os(macOS)
                        if provider == .chat { SubscriptionLogin() }
                    #endif
                    Text(
                        "Open the document menu and choose Edit with AI. Review the proposed Markdown before saving."
                    ).font(.caption)
                    if provider == .api {
                        TextField("OpenAI-compatible base URL ending in /v1", text: $base)
                        TextField("Model ID", text: $model)
                        SecureField("API key (optional)", text: $key)
                        Text(
                            "API usage may incur separate charges. Leave the key blank to use the saved key for this address."
                        ).font(.caption)
                    }
                    Button("Save assistant") {
                        do {
                            if provider == .api {
                                if !base.isEmpty || !key.isEmpty { _ = try endpoint(base) }
                                if !key.isEmpty { try Vault.set("ai:" + base, key) }
                            }
                            let defaults = UserDefaults.standard
                            defaults.set(base, forKey: "base")
                            defaults.set(model, forKey: "model")
                            defaults.set(provider.rawValue, forKey: "aiProvider")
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
        #endif
    }
}

#if os(macOS)
    struct SubscriptionLogin: View {
        @State private var status = "Checking Codex sign-in…"
        @State private var running = false
        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Label(
                    status,
                    systemImage: status == "Signed in with ChatGPT"
                        ? "checkmark.circle.fill" : "person.crop.circle")
                Text("Uses Codex on this Mac and your ChatGPT allowance.").font(.caption).foregroundStyle(
                    .secondary)
                if status == "Codex CLI is unavailable." {
                    Link(
                        "Install Codex CLI",
                        destination: URL(string: "https://developers.openai.com/codex/cli/")!)
                } else if status != "Signed in with ChatGPT" {
                    Button(running ? "Continue in your browser…" : "Sign in with ChatGPT on this Mac") {
                        Task {
                            running = true
                            status = await Task.detached { Intelligence.signIn() }.value
                            running = false
                        }
                    }.disabled(running || status.hasPrefix("Checking"))
                }
            }.task { status = await Task.detached { Intelligence.subscriptionStatus() }.value }
        }
    }
#endif
