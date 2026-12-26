import SwiftUI

struct Preferences: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @AppStorage("theme") var theme = Theme.black
    @State private var manage: NotebookGroup?
    @State private var error = ""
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
                #if os(macOS)
                    MCPSettings()
                    Section("Writing assistant") {
                        Picker("Local model", selection: $provider) {
                            Assistant.providerOptions
                        }.onChange(of: provider) { _, value in
                            UserDefaults.standard.set(value.rawValue, forKey: "aiProvider")
                        }
                        Text("Use Edit with AI in a document’s menu to preview a change before applying it.")
                    }
                #endif
            }.formStyle(.grouped).autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
            if !error.isEmpty { Text(error).foregroundStyle(.red).padding() }
        }
        .sheet(item: $manage) { GroupOptions(group: $0).environmentObject(library) }
        .preferredColorScheme(theme.palette.dark ? .dark : .light).tint(theme.palette.accent)
        .disabled(library.busy).interactiveDismissDisabled(library.busy)
        #if os(macOS)
            .frame(width: 510, height: 620)
        #endif
    }
}

#if os(macOS)
    private struct MCPSettings: View {
        @AppStorage(LocalMCP.enabledKey) private var enabled = false
        @State private var copied = false
        var body: some View {
            Section("Local MCP") {
                HStack {
                    Toggle("Enable local MCP", isOn: $enabled).toggleStyle(.switch).tint(.purple)
                    Spacer()
                    if enabled {
                        Button {
                            NSPasteboard.general.clearContents()
                            copied = NSPasteboard.general.setString(LocalMCP.setup, forType: .string)
                        } label: {
                            Label(
                                copied ? "Copied" : "Copy agent instructions",
                                systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                Text(
                    "Any local program running as you can use MCP to read, create, edit and move documents to Trash in every linked folder, including folders added later. Changes are immediate, even when Knots is closed. An agent may send content to its provider."
                ).font(.callout).foregroundStyle(.secondary)
                if enabled {
                    Text("Paste this into a trusted agent on this Mac. Copy again if you move the app.")
                        .fontWeight(.medium)
                    Text(verbatim: LocalMCP.setup).font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }.onChange(of: enabled) { _, _ in
                copied = false
                UserDefaults.standard.synchronize()
            }
        }
    }
#endif
