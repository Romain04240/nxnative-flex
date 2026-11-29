import SwiftUI

struct KeyCatalogueView: View {
    @ObservedObject var store: FlexStore
    let language: String
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Draft?
    @State private var draftName = ""
    @State private var removal: KeyVersion?

    private enum Draft: Identifiable {
        case importFile(URL)
        case rename(UUID)

        var id: String {
            switch self {
            case .importFile: "import"
            case .rename: "rename"
            }
        }
    }

    private func label(_ title: String) -> String { Copy.text(title, language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(label("Key versions")).font(.headline)
                Spacer()
                Button(label("Close")) { dismiss() }
            }
            if let error = store.error {
                Label(label(error), systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange)
            }
            if store.configuration.versions.isEmpty {
                Text(label("No key versions yet.")).foregroundStyle(.secondary)
            } else {
                ViewThatFits(in: .vertical) {
                    versions
                    ScrollView { versions }
                }
                .frame(maxHeight: 350)
            }
            HStack {
                if store.canMigrateKeys {
                    Button(label("Import existing keys")) { Task { await store.migrateLegacyKeys() } }
                }
                Spacer()
                if store.busy { ProgressView().controlSize(.small) }
                Button(label("Add a key version…")) {
                    guard let file = chooseFile() else { return }
                    let base = file.lastPathComponent
                    let names = Set(store.configuration.versions.map(\.name))
                    draftName = base
                    var number = 2
                    while names.contains(draftName) {
                        draftName = "\(base) (\(number))"
                        number += 1
                    }
                    draft = .importFile(file)
                }.buttonStyle(.borderedProminent)
            }
            .disabled(store.busy || !store.canWriteConfiguration)
        }
        .padding(18)
        .frame(width: 530)
        .alert(label("Key version name"),
               isPresented: Binding(get: { draft != nil }, set: { if !$0 { draft = nil } }),
               presenting: draft) { draft in
            TextField(label("Key version name"), text: $draftName)
            Button(label("Save")) {
                switch draft {
                case .importFile(let file):
                    let name = draftName
                    Task { await store.addKey(file, name: name) }
                case .rename(let id):
                    store.renameKey(id, to: draftName)
                }
            }
            Button(label("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(label("Remove this key version?"),
                            isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                            presenting: removal) { version in
            Button(label("Remove"), role: .destructive) { Task { await store.removeKey(version.id) } }
        } message: { version in
            Text(version.name)
        }
    }

    private var versions: some View {
        VStack(spacing: 8) {
            ForEach(store.configuration.versions) { version in
                let usage = store.keyUsage(version.id)
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(version.name).lineLimit(1)
                        if version.removing == true {
                            Text(label("Removal pending")).font(.caption).foregroundStyle(.secondary)
                        } else if let date = version.importedAt {
                            Text(date, style: .date).font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(label("Import pending")).font(.caption).foregroundStyle(.secondary)
                        }
                        if usage.profiles + usage.jobs > 0 {
                            Text("\(label("Profiles")) \(usage.profiles) · \(label("Queue")) \(usage.jobs)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Menu {
                        if version.removing != true {
                            Button(label("Rename…")) {
                                draftName = version.name
                                draft = .rename(version.id)
                            }
                            if version.importedAt == nil {
                                Button(label("Resume key import…")) {
                                    Task {
                                        if await store.resumeKeyImport(version), let file = chooseFile() {
                                            await store.resumeKeyImport(version, file: file)
                                        }
                                    }
                                }
                            }
                        }
                        if usage.profiles > 0 {
                            let alternatives = store.configuration.versions.filter { $0.ready && $0.id != version.id }
                            Menu(label("Choose another key for profiles")) {
                                ForEach(alternatives) { key in
                                    Button(key.name) { store.replaceProfileKeys(version.id, with: key.id) }
                                }
                            }.disabled(alternatives.isEmpty)
                        }
                        Button(label("Remove"), role: .destructive) { removal = version }
                            .disabled(usage.profiles != 0)
                    } label: {
                        Image(systemName: "ellipsis.circle").accessibilityLabel(version.name)
                    }
                    .fixedSize()
                    .disabled(store.busy || !store.canWriteConfiguration)
                }
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private func chooseFile() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}
