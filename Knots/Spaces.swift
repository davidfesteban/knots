import SwiftUI
import UniformTypeIdentifiers

struct Onboarding: View {
    @EnvironmentObject var library: Library
    @AppStorage("theme") var theme = Theme.beige
    @Binding var settings: Bool
    @State private var examples = true
    @State private var name = "Personal"
    @State private var picker = false
    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fileImporter(isPresented: $picker, allowedContentTypes: [.folder]) { result in
            do {
                let url = try result.get()
                Task { await library.choose(url, name: clean(name), makeDefault: true, examples: examples) }
            } catch { library.problem = error.localizedDescription }
        }
    }
    private var content: some View {
        VStack(spacing: 18) {
            Mark().scaleEffect(1.7).padding(.bottom, 12)
            Text("Welcome to Knots").font(.system(size: 33, weight: .semibold, design: .serif))
            Text("Choose your default local space. You can add other folders or cloud groups later.")
                .foregroundStyle(theme.palette.muted).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 9) {
                Text("Space name").font(.caption.weight(.medium))
                TextField("Personal", text: $name).textFieldStyle(.plain).padding(12)
                    .background(theme.palette.card, in: RoundedRectangle(cornerRadius: 12))
                Toggle("Include four example notes", isOn: $examples).toggleStyle(.switch).font(.subheadline)
            }
            Button {
                Task { await library.createLocalHome(name: clean(name), examples: examples) }
            } label: {
                Label("Use Documents / Knots", systemImage: "folder.badge.plus")
                    .frame(maxWidth: .infinity).padding(13).background(
                        theme.palette.accent, in: RoundedRectangle(cornerRadius: 14)
                    )
                    .foregroundStyle(theme.palette.onAccent)
            }.disabled(clean(name).isEmpty)
            Button {
                picker = true
            } label: {
                Label("Choose a folder or iCloud Drive", systemImage: "folder")
                    .frame(maxWidth: .infinity).padding(12).background(
                        theme.palette.wash, in: RoundedRectangle(cornerRadius: 14))
            }.disabled(clean(name).isEmpty)
            if !library.groups.isEmpty { Button("Open existing groups") { settings = true } }
            Text("Your notes are saved as Markdown files.").font(.caption).foregroundStyle(
                theme.palette.muted)
        }.buttonStyle(.plain).padding(22).frame(maxWidth: 405)
    }
}

struct AddGroup: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var folder: URL?
    @State private var picker = false
    @State private var cloud = false
    @State private var address = ""
    @State private var token = ""
    @State private var key = ""
    @State private var upload = false
    @State private var error = ""
    var body: some View {
        VStack {
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Text("New group").font(.headline)
                Spacer()
                Button("Add") { add() }.disabled(
                    clean(name).isEmpty || (cloud ? address.isEmpty || !validGroup(key) : folder == nil))
            }.padding()
            Form {
                Section("Name") { TextField("Travel", text: $name) }
                Section("Where should this group live?") {
                    Picker("Storage", selection: $cloud) {
                        Text("Folder").tag(false)
                        Text("Cloud").tag(true)
                    }.pickerStyle(.segmented)
                    if cloud {
                        TextField("https://your-server.example", text: $address)
                        TextField("Group ID", text: $key)
                        SecureField("Access token", text: $token)
                        Text(
                            "Use the same server and group ID on each device. IDs use lowercase letters, digits, hyphens and underscores. Leave the token blank to reuse the saved one."
                        ).font(.caption)
                        if let active = library.active, active.bookmark != nil {
                            Toggle("Copy all Markdown from “" + active.name + "”", isOn: $upload)
                            if upload {
                                Text(
                                    "This uploads every top-level Markdown file in the folder. The original group stays on this device."
                                ).foregroundStyle(.orange)
                            }
                        }
                    } else {
                        Button {
                            picker = true
                        } label: {
                            Label(folder?.lastPathComponent ?? "Choose folder…", systemImage: "folder")
                        }
                        Text(
                            "Choose a separate folder on this device or in iCloud Drive. Each folder belongs to one group."
                        ).font(.caption)
                    }
                }
            }.formStyle(.grouped).autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
            if library.busy { ProgressView().padding() }
            if !error.isEmpty { Text(error).foregroundStyle(.red).padding() }
        }
        .onAppear { address = library.groups.compactMap(\.address).first ?? "" }
        .onChange(of: cloud) { _, _ in upload = false }
        .onChange(of: address) { _, _ in
            token = ""
            upload = false
        }
        .fileImporter(isPresented: $picker, allowedContentTypes: [.folder]) { result in
            do {
                folder = try result.get()
                if name.isEmpty { name = folder?.lastPathComponent ?? "" }
            } catch { self.error = error.localizedDescription }
        }
        .disabled(library.busy).interactiveDismissDisabled(library.busy)
        #if os(macOS)
            .frame(width: 475, height: 520)
        #endif
    }
    func add() {
        Task {
            do {
                if cloud {
                    try await library.connect(
                        address: address, key: key, token: token, name: clean(name), upload: upload)
                } else if let folder {
                    try await library.attach(folder, name: clean(name), makeDefault: false, examples: false)
                } else {
                    return
                }
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct GroupOptions: View {
    let group: NotebookGroup
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var preview: GroupContents?
    @State private var typed = ""
    @State private var confirming = false
    @State private var error = ""
    @State private var loading = false
    var body: some View {
        VStack {
            HStack {
                Text("Manage group").font(.title2.bold())
                Spacer()
                Button("Close") { dismiss() }
            }.padding()
            Form {
                Section(group.address == nil ? "Folder" : "Cloud") {
                    Label(group.name, systemImage: group.icon).font(.headline)
                    Text(group.location).font(.caption).textSelection(.enabled)
                    HStack {
                        TextField("Group name", text: $name)
                        Button("Rename") {
                            if library.groups.contains(where: {
                                $0.id != group.id
                                    && $0.name.localizedCaseInsensitiveCompare(clean(name)) == .orderedSame
                            }) {
                                error = "Choose another name."
                                return
                            }
                            library.rename(group.id, to: clean(name))
                            dismiss()
                        }.disabled(clean(name).isEmpty || clean(name) == group.name)
                    }
                    if group.bookmark != nil {
                        if library.defaultID == group.id {
                            Label("Default local space", systemImage: "house.fill")
                        } else {
                            Button("Make default local space") {
                                library.setDefault(group.id)
                                dismiss()
                            }
                        }
                    }
                }
                Section("Remove from this device") {
                    Text("Disconnect this group and keep every file and server document.").font(.caption)
                    Button("Disconnect group") { confirming = true }
                }
                Section("Delete permanently") {
                    if let preview {
                        if preview.owned {
                            Text(
                                "Erase \(preview.live.count) documents and \(preview.trash.count) items in Trash from this location, including synced copies. This cannot be undone."
                            ).font(.callout)
                            TextField("Type “" + group.name + "” to confirm", text: $typed)
                                .autocorrectionDisabled()
                            Button("Delete group and contents", role: .destructive) { remove(preview) }
                                .disabled(typed != group.name)
                        } else {
                            Text(
                                "This folder contains Markdown files Knots cannot identify as its own. Disconnect the group to preserve them."
                            ).font(.callout)
                        }
                    } else {
                        Button("Review contents before deleting…", role: .destructive) {
                            loading = true
                            Task {
                                defer { loading = false }
                                do { preview = try await library.removalPreview(group) } catch {
                                    self.error = error.localizedDescription
                                }
                            }
                        }
                    }
                }
            }.formStyle(.grouped)
            if loading || library.busy { ProgressView().padding() }
            if !error.isEmpty { Text(error).foregroundStyle(.red).padding() }
        }.disabled(library.busy || loading).interactiveDismissDisabled(library.busy || loading)
            .onAppear { name = group.name }
            .alert("Disconnect “" + group.name + "”?", isPresented: $confirming) {
                Button("Disconnect", role: .destructive) { remove(nil) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The documents stay where they are.")
            }
            #if os(macOS)
                .frame(width: 490, height: 540)
            #endif
    }
    func remove(_ data: GroupContents?) {
        Task {
            do {
                try await library.remove(group, erase: data)
                dismiss()
            } catch {
                self.error = error.localizedDescription
                preview = nil
                typed = ""
            }
        }
    }
}
