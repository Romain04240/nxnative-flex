import SwiftUI
import UniformTypeIdentifiers

@MainActor
private final class FlexLifecycle: NSObject, NSApplicationDelegate {
    weak var store: FlexStore?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store, store.busy else { return .terminateNow }
        store.warnQuit()
        return .terminateCancel
    }
}

private enum FlexTheme {
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 0.88, green: 0.66, blue: 0.50, alpha: 1)
        }
        return NSColor(srgbRed: 0.51, green: 0.30, blue: 0.21, alpha: 1)
    })
}

@main
struct FlexApp: App {
    @NSApplicationDelegateAdaptor(FlexLifecycle.self) private var lifecycle
    @StateObject private var store = FlexStore()
    @AppStorage("interfaceLanguage") private var interfaceLanguage = "en"

    var body: some Scene {
        Window("NXNative Flex", id: "main") {
            FlexWindow(store: store, language: $interfaceLanguage)
                .frame(minWidth: 740, minHeight: 540)
                .tint(FlexTheme.accent)
                .onAppear { lifecycle.store = store; store.detectTeamsOnLaunch() }
        }
        .defaultSize(width: 840, height: 640)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

private enum WorkspaceAnchor: Hashable { case prepare }

private struct WorkspaceHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private enum PrepareMode: String, CaseIterable {
    case game, ipa

    var title: String { self == .game ? "Build a game" : "Import an IPA" }
}

private enum AdvancedPage: String, CaseIterable {
    case picture, performance, controls, build

    var title: String {
        switch self {
        case .picture: "Picture"
        case .performance: "Performance"
        case .controls: "Controllers and audio"
        case .build: "Compilation"
        }
    }

    init(setting: String) {
        switch setting {
        case "DM_TOUCH_HAPTICS", "DM_RUMBLE", "DM_RUMBLE_GAIN", "DM_RUMBLE_MIN",
             "DM_PAD_PRESS_TO_JOIN", "DM_SW2", "DM_MIC", "DM_MIC_GAIN":
            self = .controls
        case "DM_FPS_TARGET", "DM_PRESENT_UPSCALE", "DM_UPSCALER", "DM_PRESENT_SNAP",
             "DM_PSO_MTL4", "DM_PSO_PREBUILD", "DM_NVN_ENC_THREAD", "DM_FPS_HOLD", "DM_METAL_HUD":
            self = .performance
        default:
            self = .picture
        }
    }
}

private enum QueueRemoval {
    case job(Job)
    case recovery(DeferredExport)

    var isRecovery: Bool {
        if case .recovery = self { return true }
        return false
    }
}

private struct FlexWindow: View {
    @ObservedObject var store: FlexStore
    @Binding var language: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inputs: [URL] = []
    @State private var gameName = ""
    @State private var profileName = ""
    @State private var customCommit = ""
    @State private var showAdvanced = false
    @AppStorage("advancedSettingsPage") private var advancedPage: AdvancedPage = .picture
    @State private var showCommit = false
    @State private var saveProfile = false
    @State private var contentHeight: CGFloat = 0
    private let interfaceLanguages = [("fr", "Français"), ("en", "English"), ("it", "Italiano"),
                                      ("es", "Español"), ("pt", "Português"), ("de", "Deutsch")]
    @AppStorage("preparationMode") private var prepareMode: PrepareMode = .game
    @State private var signingProfile: URL?
    @State private var showQueue = false
    @State private var showKeyVersions = false
    @State private var keyRevisionApproval: Job?
    @State private var queueRemoval: QueueRemoval?
    @State private var queueHeight: CGFloat = 0
    @FocusState private var queueButtonFocused: Bool

    private func label(_ english: String) -> String { Copy.text(english, language: language) }

    var body: some View {
        ScrollViewReader { scroll in
            VStack(spacing: 0) {
                header(scroll)
                if let error = store.configurationError ?? store.error { errorBanner(error) }
                if store.keyCleanupPending {
                    HStack {
                        Label(label("Private key cleanup is pending."), systemImage: "exclamationmark.circle")
                        Button(label("Retry")) { store.retryKeyCleanup() }.disabled(store.busy)
                    }.padding(.vertical, 6)
                }
                GeometryReader { viewport in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            prepareView.id(WorkspaceAnchor.prepare)
                        }
                        .padding(.horizontal, 22)
                        .padding(.top, 14)
                        .padding(.bottom, 4)
                        .frame(maxWidth: 710, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .background {
                            GeometryReader { content in
                                Color.clear.preference(key: WorkspaceHeight.self, value: content.size.height)
                            }
                        }
                    }
                    .onPreferenceChange(WorkspaceHeight.self) { contentHeight = $0 }
                    .scrollDisabled(contentHeight > 0 && contentHeight <= viewport.size.height + 1)
                    .scrollBounceBehavior(.basedOnSize, axes: .vertical)
                    .defaultScrollAnchor(.top)
                }
                if store.busy || !store.status.isEmpty {
                    Divider()
                    activityView
                }
                Divider()
                prepareFooter
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: store.busy)
        .sheet(isPresented: $showKeyVersions) { KeyCatalogueView(store: store, language: language) }
    }

    private func errorBanner(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
            Text(label(error)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            if store.configurationError == nil {
                Button { store.dismissError() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel(label("Close"))
            }
        }
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func header(_ scroll: ScrollViewProxy) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable().frame(width: 46, height: 46)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("NXNative Flex").font(.title3.weight(.semibold))
                Link(label("Powered by NxNative"), destination: URL(string: "https://github.com/seedds/nxnative")!)
                    .font(.caption).foregroundStyle(Color(red: 0.94, green: 0.76, blue: 0.63))
                    .help(label("NxNative by seedds and contributors"))
            }
            Spacer(minLength: 12)
            engineMenu(scroll)
            keyMenu
            Menu {
                ForEach(interfaceLanguages, id: \.0) { item in
                    Button {
                        language = item.0
                    } label: {
                        if language == item.0 { Label(item.1, systemImage: "checkmark") }
                        else { Text(item.1) }
                    }
                }
            } label: {
                Label(language.uppercased(), systemImage: "globe")
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel(label("Interface language"))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .controlSize(.regular)
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.22, green: 0.26, blue: 0.30),
                                            Color(red: 0.10, green: 0.13, blue: 0.16)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func engineMenu(_ scroll: ScrollViewProxy) -> some View {
        Menu {
            if let active = store.engine.active {
                Text("\(label("Installed revision")) · \(active.short)")
            } else { Text(label("NxNative is not installed.")) }
            Divider()
            Button(label("Check for updates")) { store.checkUpdates() }.disabled(store.busy)
            Button(label("Install recommended revision")) { store.install(.recommended) }
                .disabled(store.busy || store.engine.active?.sha == Revision.recommended.sha)
            if !store.revisions.isEmpty {
                Menu(label("Recent revisions")) {
                    ForEach(store.revisions) { revision in
                        Button("\(revision.short) · \(revision.subject)") { store.install(revision) }
                            .disabled(store.busy || store.engine.active?.sha == revision.sha)
                    }
                }
            }
            if let previous = store.engine.previous {
                Button("\(label("Return to")) \(previous.short)") { store.install(previous) }.disabled(store.busy)
            }
            Button(label("Install a specific commit")) {
                showCommit = true
                jump(to: .prepare, using: scroll)
            }.disabled(store.busy)
            Divider()
            Link(label("Xcode and build requirements"),
                 destination: URL(string: "https://github.com/seedds/nxnative#requirements")!)
            if FileManager.default.fileExists(atPath: store.engineLog.path) {
                Button(label("Open log")) { NSWorkspace.shared.open(store.engineLog) }
            }
        } label: { Label(label("Engine"), systemImage: "arrow.clockwise") }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var keyMenu: some View {
        Menu {
            Picker(label("Selected key"), selection: option(\.keyID)) {
                Text(label("None")).tag(UUID?.none)
                ForEach(store.configuration.versions.filter { $0.ready || $0.id == store.options.keyID }) { version in
                    Text(version.name).tag(Optional(version.id)).disabled(!version.ready)
                }
            }.pickerStyle(.inline).disabled(store.busy || !store.canWriteConfiguration)
            Divider()
            if store.canMigrateKeys {
                Button(label("Import existing keys")) { Task { await store.migrateLegacyKeys() } }
                    .disabled(store.busy || !store.canWriteConfiguration)
            }
            Button(label("Manage key versions…")) { showKeyVersions = true }
        } label: { Label(label("Keys"), systemImage: store.options.keyID == nil ? "key" : "key.fill") }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var prepareView: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                Text(label("Prepare")).font(.title3.weight(.semibold))
                Spacer()
                if prepareMode == .game {
                    if store.engine.active == nil {
                        Button(label("Install NxNative")) { store.install(.recommended) }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.busy)
                    }
                    profileMenu
                }
            }
            if showCommit { commitEntry }
            Picker(label("Preparation type"), selection: $prepareMode) {
                ForEach(PrepareMode.allCases, id: \.self) { Text(label($0.title)).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 400)

            if prepareMode == .game {
                if saveProfile { profileEntry }
                gameView
                DisclosureGroup(label("Advanced settings"), isExpanded: $showAdvanced) {
                    advancedView.padding(.top, 9)
                }
            } else { importView }
        }
    }

    private var commitEntry: some View {
        HStack {
            TextField(label("Full Git commit"), text: $customCommit).font(.body.monospaced())
            Button(label("Install")) {
                store.install(Revision(sha: enteredCommit, date: "", subject: "NxNative"))
                showCommit = false
                customCommit = ""
            }.disabled(!Revision.valid(enteredCommit) || store.busy)
            Button(label("Close")) { showCommit = false }
        }
    }

    private var profileMenu: some View {
        Menu {
            Button(label("Save current settings")) { saveProfile = true }
            if !store.configuration.profiles.isEmpty {
                Divider()
                ForEach(store.configuration.profiles) { profile in
                    Button(profile.name) { store.updateOptions(profile.options) }
                }
                Menu(label("Remove")) {
                    ForEach(store.configuration.profiles) { profile in
                        Button(profile.name) { store.deleteProfile(profile) }
                    }
                }
            }
        } label: { Label(label("Build profiles"), systemImage: "square.stack") }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var profileEntry: some View {
        HStack {
            TextField(label("Profile name"), text: $profileName)
            Button(label("Save current settings")) {
                store.saveProfile(profileName)
                profileName = ""
                saveProfile = false
            }.disabled(profileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(label("Cancel")) { saveProfile = false }
        }
    }

    private var importView: some View {
        VStack(alignment: .leading, spacing: 15) {
            GroupBox(label("IPA or Xcode archive")) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Button(label("Choose a file…")) {
                            let panel = NSOpenPanel()
                            panel.allowedContentTypes = ["ipa", "xcarchive"].compactMap { UTType(filenameExtension: $0) }
                            panel.treatsFilePackagesAsDirectories = false
                            if panel.runModal() == .OK, let file = panel.url {
                                signingProfile = nil
                                store.inspectIPA(file)
                            }
                        }.disabled(store.busy)
                        if let file = store.ipaSource { Text(file.lastPathComponent).lineLimit(1) }
                    }
                    if let info = store.ipaPreview {
                        Text(info.name).font(.headline)
                        Text([info.version, info.identifier].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        if !isXcodeArchive {
                            Text(label(info.hasProfile ? "A provisioning profile is present." : "A provisioning profile is needed."))
                                .foregroundStyle(.secondary)
                            HStack {
                                Button(label("Choose signing profile…")) {
                                    let panel = NSOpenPanel()
                                    panel.allowedContentTypes = [UTType(filenameExtension: "mobileprovision")].compactMap { $0 }
                                    if panel.runModal() == .OK { signingProfile = panel.url }
                                }.disabled(store.busy)
                                if let profile = signingProfile {
                                    Text(profile.lastPathComponent).lineLimit(1)
                                    Button(label("Remove")) { signingProfile = nil }
                                }
                            }
                            if signingProfile != nil {
                                Text(label("Signing an IPA without an Xcode archive is experimental."))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
            }
            GroupBox(label("Install on")) {
                VStack(alignment: .leading, spacing: 11) {
                    Text(label("Physical devices")).font(.caption).foregroundStyle(.secondary)
                    devicePicker
                    if isXcodeArchive || signingProfile != nil { teamPicker }
                    HStack {
                        Text(label("Export folder"))
                        if !store.options.destination.isEmpty {
                            Text(URL(fileURLWithPath: store.options.destination).lastPathComponent).lineLimit(1)
                        }
                        Button(label("Choose…")) { chooseDestination() }
                        if let favorite = cloudFavorite {
                            Button("IPA jeux switch") { setOption(\.destination, favorite.path) }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
            }

        }
    }

    private var isXcodeArchive: Bool { store.ipaSource?.pathExtension.lowercased() == "xcarchive" }

    private var teamPicker: some View {
        HStack {
            if store.teams.count > 1 {
                detectedTeamPicker
            } else {
                TextField(label("Apple Team ID"), text: option(\.team))
                    .font(.body.monospaced())
                    .help(label("Use the 10-character ID of your Apple development team in Xcode."))
            }
            Button(label("Detect Apple team")) { store.detectTeams() }.disabled(store.busy)
        }
    }

    private var detectedTeamPicker: some View {
        let value = store.options.team
        let selection: Binding<String> = option(\.team)
        return Picker(label("Apple Team ID"), selection: selection) {
            if !store.teams.contains(value) {
                Text(verbatim: value.isEmpty ? label("Choose an Apple team") : value).tag(value)
            }
            ForEach(store.teams, id: \.self) { team in Text(verbatim: team).tag(team) }
        }
    }

    private var devicePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker(label("Physical devices"), selection: option(\.device)) {
                    Text(label(prepareMode == .ipa ? "Choose a physical iPhone or iPad." : "Export only")).tag(Device?.none)
                    if let device = store.options.device, !store.devices.contains(device) {
                        Text("\(device.name) · \(label(store.devicesScanned ? "Offline" : "Detected"))").tag(Optional(device)).disabled(true)
                    }
                    ForEach(store.devices) { device in
                        let state = label(device.online == true ? "Connected" : (device.online == false ? "Offline" : "Detected"))
                        Text("\(device.name) · \(state)").tag(Optional(device)).disabled(device.online == false)
                    }
                }.labelsHidden()
                Button(label("Refresh")) { store.refreshDevices() }.disabled(store.busy)
            }
            DisclosureGroup(label("Simulators")) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(label("IPAs are installed on physical devices."))
                        .foregroundStyle(.secondary)
                    if store.simulators.isEmpty { Text(label(store.simulatorsScanned ? "No simulator found." : "Refresh to find devices.")) }
                    ForEach(store.simulators) { simulator in
                        Label([simulator.name, simulator.runtime, label(simulator.state == "Booted" ? "Running simulator" : "Stopped simulator")]
                            .compactMap { $0 }.joined(separator: " · "), systemImage: "iphone.gen3")
                    }
                }.font(.caption)
            }
        }
    }

    private var gameView: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox(label("Game files")) {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(label("Game name"), text: $gameName)
                    HStack {
                        Button(label("Add files…")) { selectGameFiles() }
                        Button(label("Choose a game folder…")) { selectGameFolder() }
                    }
                    if inputs.isEmpty {
                        Text(label("Add the base game, its update and any DLC you want to include."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(inputs, id: \.self) { file in
                        HStack {
                            Label(file.lastPathComponent, systemImage: "doc")
                                .lineLimit(1)
                                .help(file.path)
                            Spacer()
                            Button {
                                inputs.removeAll { $0 == file }
                            } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(label("Remove file"))
                        }
                    }
                }.padding(5)
            }
            GroupBox(label("Build settings")) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow {
                        Text(label("Platform"))
                        Picker("", selection: option(\.platform)) {
                            ForEach(Platform.allCases) { Text($0.rawValue).tag($0) }
                        }.labelsHidden()
                    }
                    GridRow {
                        Text(label("Game language"))
                        Picker("", selection: option(\.language)) {
                            ForEach(GameLanguage.allCases) { Text($0.label).tag($0) }
                        }.labelsHidden()
                    }
                    if store.options.platform == .mobile {
                        GridRow {
                            Text(label("Apple Team ID"))
                            teamPicker.frame(maxWidth: 360, alignment: .leading)
                        }
                        GridRow {
                            Text(label("Physical devices"))
                            devicePicker.frame(maxWidth: 360, alignment: .leading)
                        }
                    }
                    GridRow {
                        Text(label("Export folder"))
                        HStack {
                            if !store.options.destination.isEmpty {
                                Text(URL(fileURLWithPath: store.options.destination).lastPathComponent)
                                    .lineLimit(1)
                                    .help(store.options.destination)
                            }
                            Button(label("Choose…")) { chooseDestination() }
                            if let favorite = cloudFavorite {
                                Button("IPA jeux switch") { setOption(\.destination, favorite.path) }
                                    .help("iCloud Drive")
                            }
                        }
                    }
                }.padding(5)
            }

        }
    }

    private var waitingCount: Int { store.configuration.jobs.filter { $0.state == .waiting }.count }

    private func jump(to anchor: WorkspaceAnchor, using scroll: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { scroll.scrollTo(anchor, anchor: .top) }
    }

    private var prepareFooter: some View {
        HStack(spacing: 9) {
            Button {
                showQueue.toggle()
            } label: {
                HStack(spacing: 6) {
                    Label(label("Queue"), systemImage: "list.bullet")
                    if store.activeJob != nil {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(FlexTheme.accent)
                            .accessibilityLabel(label("Running"))
                    }
                    if waitingCount > 0 {
                        Text(waitingCount.formatted())
                            .font(.caption.monospacedDigit())
                            .padding(.horizontal, 5).background(.quaternary, in: Capsule())
                    }
                }
            }
            .focusable()
            .focused($queueButtonFocused)
            .popover(isPresented: $showQueue, arrowEdge: .bottom) { queueView }
            .onChange(of: showQueue) { _, shown in
                if !shown { queueButtonFocused = true }
            }
            Spacer()
            if prepareMode == .game {
                Button(label("Add to queue")) {
                    if store.addJob(name: gameName, inputs: inputs) {
                        inputs = []
                        gameName = ""
                        showAdvanced = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(inputs.isEmpty || store.engine.active == nil || !store.canWriteConfiguration)
            } else {
                Button(label(isXcodeArchive || signingProfile != nil ? "Sign and install" : "Install IPA")) {
                    _ = store.addImport(profile: signingProfile)
                }.buttonStyle(.borderedProminent)
                    .disabled(store.busy || store.ipaPreview == nil || !store.canWriteConfiguration)
            }
        }
        .frame(maxWidth: 666)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var advancedView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker(label("Advanced settings"), selection: $advancedPage) {
                ForEach(AdvancedPage.allCases, id: \.self) { Text(label($0.title)).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            GroupBox {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    if advancedPage == .picture {
                        settingRow("Render scale") { renderScale }
                    }
                    if advancedPage == .performance {
                        settingRow("Show frame rate") {
                            Toggle(label("Show frame rate"), isOn: option(\.showFPS))
                                .labelsHidden().toggleStyle(.switch)
                        }
                    }
                    if advancedPage == .controls {
                        settingRow("Controller motion") {
                            Toggle(label("Controller motion"), isOn: option(\.motion))
                                .labelsHidden().toggleStyle(.switch)
                        }
                    }
                    ForEach(AdvancedSetting.settings.filter {
                        ($0.target == nil || $0.target == store.options.platform) && AdvancedPage(setting: $0.id) == advancedPage
                    }) { setting in
                        settingRow(setting.label) { advancedControl(setting) }
                    }
                    if advancedPage == .build {
                        if store.options.platform == .mobile {
                            settingRow("Existing bundle identifier (optional)") {
                                TextField(label("Game default"), text: Binding(
                                    get: { store.options.bundleIdentifier ?? "" },
                                    set: { setOption(\.bundleIdentifier, $0.isEmpty ? nil : $0) }
                                ))
                                .help(label("Leave blank for a stable identifier based on the team and game."))
                            }
                        }
                        settingRow("GPU targets (optional)") {
                            TextField(label("Automatic"), text: Binding(
                                get: { store.options.gpu ?? "" }, set: { setOption(\.gpu, $0.isEmpty ? nil : $0) }
                            )).help(label("Use NxNative's automatic GPU choice if unsure."))
                        }
                        if store.options.platform == .mac {
                            settingRow("Prebake shaders") { buildChoice("Prebake shaders", \.prebake) }
                            settingRow("Compile only shaders seen in playtests") { buildChoice("Compile only shaders seen in playtests", \.seenShaders) }
                        }
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(label("Availability of these settings depends on the game and device."))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(label("Reset advanced settings")) { resetAdvanced() }
            }
        }
    }

    private func settingRow<Content: View>(_ title: String, @ViewBuilder control: () -> Content) -> some View {
        GridRow(alignment: .center) {
            Text(label(title)).lineLimit(2)
                .frame(width: 204, alignment: .leading)
            control().frame(maxWidth: 340, alignment: .leading)
        }
    }

    private var renderScale: some View {
        HStack {
            Toggle(label("Set render scale on supported games"), isOn: Binding(
                get: { store.options.renderScale != nil },
                set: { setOption(\.renderScale, $0 ? 1.0 : nil) }
            )).labelsHidden().toggleStyle(.switch)
            if let scale = store.options.renderScale {
                Slider(value: Binding(
                    get: { store.options.renderScale ?? 1 }, set: { setOption(\.renderScale, $0) }
                ), in: 0.5...1, step: 0.05) { Text(label("Render scale")) }.labelsHidden()
                Text(scale.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
            } else { Text(label("Game default")).foregroundStyle(.secondary) }
        }.accessibilityLabel(label("Render scale"))
    }

    private func resetAdvanced() {
        var options = store.options
        options.advanced = nil
        options.bundleIdentifier = nil
        options.renderScale = nil
        options.gpu = nil
        options.prebake = nil
        options.seenShaders = nil
        options.showFPS = false
        options.motion = true
        store.updateOptions(options)
    }

    private func buildChoice(_ title: String, _ setting: WritableKeyPath<BuildOptions, Bool?>) -> some View {
        Picker(label(title), selection: option(setting)) {
            Text(label("Game default")).tag(Bool?.none)
            Text(label("On")).tag(Optional(true))
            Text(label("Off")).tag(Optional(false))
        }.labelsHidden()
    }

    private func advancedControl(_ setting: AdvancedSetting) -> some View {
        let binding = Binding<String>(
            get: { store.options.advanced?[setting.id] ?? "" },
            set: {
                var values = store.options.advanced ?? [:]
                values[setting.id] = $0.isEmpty ? nil : $0
                setOption(\.advanced, values)
            }
        )
        return Group {
            if let range = setting.range, let step = setting.step {
                HStack {
                    Toggle(label(setting.label), isOn: Binding(
                        get: { !binding.wrappedValue.isEmpty },
                        set: { binding.wrappedValue = $0 ? String(range.lowerBound) : "" }
                    )).labelsHidden().toggleStyle(.switch)
                    if !binding.wrappedValue.isEmpty {
                        Slider(value: Binding(
                            get: { Double(binding.wrappedValue) ?? range.lowerBound },
                            set: { binding.wrappedValue = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) }
                        ), in: range, step: step) { Text(label(setting.label)) }.labelsHidden()
                        Text(binding.wrappedValue).monospacedDigit()
                    } else { Text(label("Game default")).foregroundStyle(.secondary) }
                }
            } else {
                Picker(label(setting.label), selection: binding) {
                    Text(label("Game default")).tag("")
                    ForEach(setting.choices, id: \.value) { choice in Text(label(choice.title)).tag(choice.value) }
                }.labelsHidden()
            }
        }
    }

    private var queueView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(label("Queue"), systemImage: "list.bullet").font(.title3.weight(.semibold))
                Spacer()
                Button(label("Close"), systemImage: "xmark") { showQueue = false }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
            }
            if let error = store.configurationError ?? store.error {
                Label(label(error), systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(.orange).lineLimit(3)
            }
            if store.configuration.jobs.isEmpty && store.deferredExports.isEmpty && store.recoveredExport == nil {
                Label(label("Queue is empty"), systemImage: "tray")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(store.configuration.jobs) { job in queueRow(job) }
                        if !store.deferredExports.isEmpty {
                            Text(label("Exports to recover")).font(.callout.weight(.semibold))
                                .accessibilityAddTraits(.isHeader)
                            ForEach(store.deferredExports) { pending in
                                HStack {
                                    Label(pending.name, systemImage: "externaldrive").lineLimit(1).help(pending.name)
                                    Spacer()
                                    Button(label("Recover export")) { store.recoverDeferredExport(pending.id) }
                                        .disabled(store.busy || !store.canWriteConfiguration)
                                    Menu {
                                        Button(label("Locate export folder…")) { locateRecovery(pending) }
                                        Button(label("Forget recovery entry…"), role: .destructive) {
                                            queueRemoval = .recovery(pending)
                                        }
                                    } label: { Image(systemName: "ellipsis.circle") }
                                    .menuStyle(.borderlessButton)
                                    .menuIndicator(.hidden)
                                    .fixedSize()
                                    .accessibilityLabel(label("Recovery actions"))
                                    .disabled(store.busy || !store.canWriteConfiguration)
                                }
                            }
                        }
                        if let output = store.recoveredExport {
                            HStack {
                                Label(output.lastPathComponent, systemImage: "checkmark.circle").lineLimit(1)
                                Spacer()
                                Button(label("Show export")) { store.showInFinder(output.path) }
                            }
                        }
                    }
                    .background {
                        GeometryReader { content in
                            Color.clear.preference(key: WorkspaceHeight.self, value: content.size.height)
                        }
                    }
                }
                .frame(height: queueHeight == 0 ? 90 : min(queueHeight, 300))
                .onPreferenceChange(WorkspaceHeight.self) { queueHeight = $0 }
                .scrollDisabled(queueHeight <= 300)
                .scrollBounceBehavior(.basedOnSize)
            }
            Divider()
            HStack {
                if store.busy {
                    Text(label(store.status)).font(.caption).lineLimit(1)
                } else if let summary = queueSummary {
                    Text(summary).font(.caption).lineLimit(1)
                }
                Spacer()
                Button(label("Run queue")) { store.startQueue() }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.busy || waitingCount == 0 || !store.canWriteConfiguration)
            }
        }
        .padding(16)
        .frame(width: 470)
        .onDisappear { queueHeight = 0; queueRemoval = nil }
        .confirmationDialog(label(queueRemoval?.isRecovery == true ? "Forget this recovery entry?" : "Remove this task from the queue?"),
                            isPresented: Binding(get: { queueRemoval != nil }, set: { if !$0 { queueRemoval = nil } }),
                            presenting: queueRemoval) { removal in
            Button(label(removal.isRecovery ? "Forget recovery entry" : "Remove task"), role: .destructive) {
                switch removal {
                case .job(let job): store.removeJob(job.id, discardMissingExport: true)
                case .recovery(let pending): store.forgetDeferredExport(pending.id)
                }
            }
        } message: { removal in
            Text(label(removal.isRecovery ? "The files are kept." : "The files are kept. You can recover an available export from the queue."))
        }
        .alert(label("Allow this NxNative revision to read the build key?"),
               isPresented: Binding(get: { keyRevisionApproval != nil }, set: { if !$0 { keyRevisionApproval = nil } }),
               presenting: keyRevisionApproval) { job in
            Button(label("Allow")) { store.approveKeyRevision(job) }
            Button(label("Cancel"), role: .cancel) {}
        } message: { job in
            Text(job.revision.sha)
        }
    }

    private func queueRow(_ job: Job) -> some View {
        let active = store.activeJob == job.id
        let state = active ? JobState.running : job.state
        let tint = queueTint(state)
        let title = active && store.status == "Installing on device" ? store.status : state.rawValue
        return HStack(alignment: .top, spacing: 11) {
            Image(systemName: job.importedIPA != nil ? "shippingbox" : (job.options.platform == .mac ? "macwindow" : "ipad"))
                .foregroundStyle(tint)
                .frame(width: 31, height: 31)
                .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 6))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.name).font(.headline).lineLimit(1).help(job.name)
                Text(job.importedIPA == nil
                     ? "\(job.options.platform.rawValue) · \(job.options.language.label) · \(job.revision.short)"
                     : label("Imported IPA"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let keyName = job.keyVersionName ?? store.configuration.versions.first(where: { $0.id == job.options.keyID })?.name {
                    Label(keyName, systemImage: "key").font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !active, let installed = job.installed {
                    let result = label(installed ? "Installed on device" : "IPA exported, installation incomplete")
                    Label(installed ? [result, job.installedDevice?.name].compactMap { $0 }.joined(separator: " · ") : result,
                          systemImage: installed ? "checkmark.circle" : "exclamationmark.circle")
                        .font(.caption).foregroundStyle(installed ? Color.green : Color.orange)
                }
                if let detail = job.detail {
                    Text(label(detail)).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(3).help(label(detail)).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Label(label(title), systemImage: queueIcon(state))
                .font(.caption.weight(.medium)).foregroundStyle(tint)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(tint.opacity(0.10), in: Capsule())
                .fixedSize(horizontal: true, vertical: false)
            if let path = job.artifact {
                Button { store.showInFinder(path) } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless)
                    .help(label("Show export"))
                    .accessibilityLabel(label("Show export"))
            }
            queueActions(job)
        }
        .padding(10)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.09)) }
    }

    private func queueActions(_ job: Job) -> some View {
        Menu {
            if job.artifact != nil, job.options.platform == .mobile {
                Menu(label("Install on")) {
                    ForEach(store.devices.filter { $0.online != false }) { device in
                        Button(device.name) { store.installExport(job, on: device) }
                    }
                    Button(label("Refresh")) { store.refreshDevices() }
                }.disabled(store.busy)
            }
            if FileManager.default.fileExists(atPath: store.logURL(job).path) {
                Button(label("Open log")) { NSWorkspace.shared.open(store.logURL(job)) }
            }
            if job.artifact == nil, [.failed, .cancelled, .interrupted].contains(job.state) {
                Button(label("Retry")) { store.retry(job.id) }
            }
            if job.canChooseBuildKey {
                let versions = store.configuration.versions.filter(\.ready)
                if !versions.isEmpty {
                    Menu(label("Choose key version")) {
                        ForEach(versions) { version in
                            Button(version.name) { store.replaceJobKey(job.id, with: version.id) }
                        }
                    }.disabled(store.busy || !store.canWriteConfiguration)
                }
                if job.options.keyID != nil, !store.isKeyRevisionApproved(job) {
                    Button(label("Approve key access…")) { keyRevisionApproval = job }
                        .disabled(store.busy || !store.canWriteConfiguration)
                }
            }
            if store.hasUnresolvedExport(job) {
                Button(label("Remove task and keep export…")) { queueRemoval = .job(job) }
                    .disabled(store.busy || !store.canWriteConfiguration)
            }
            Button(label("Remove")) { store.removeJob(job.id) }.disabled(store.activeJob == job.id)
        } label: { Image(systemName: "ellipsis.circle") }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(label("Job actions"))
    }

    private func queueTint(_ state: JobState) -> Color {
        switch state {
        case .waiting: .secondary
        case .running: FlexTheme.accent
        case .finished: .green
        case .failed: .red
        case .cancelled, .interrupted: .orange
        }
    }

    private func queueIcon(_ state: JobState) -> String {
        switch state {
        case .waiting: "clock"
        case .running: "arrow.triangle.2.circlepath"
        case .finished: "checkmark.circle"
        case .failed: "xmark.circle"
        case .cancelled: "stop.circle"
        case .interrupted: "pause.circle"
        }
    }

    private var queueSummary: String? {
        guard let outcome = store.queueOutcome, !outcome.parts.isEmpty else { return nil }
        return outcome.parts.map { "\($0.1.formatted()) \(label($0.0))" }.joined(separator: " · ")
    }

    private var activityView: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                if let progress = store.progress, store.busy {
                    if let fraction = progress.frac, fraction.isFinite {
                        ProgressView(value: min(1, max(0, fraction)))
                    } else { ProgressView() }
                    HStack {
                        Text(progress.name ?? label(store.status))
                        if let step = progress.step, !step.isEmpty { Text(step).foregroundStyle(.secondary) }
                        if let eta = progress.eta, eta.isFinite, (1...86_400).contains(eta) {
                            Text(Duration.seconds(eta).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated,
                                                                        maximumUnitCount: 2)))
                                .foregroundStyle(.secondary)
                        }
                    }.lineLimit(1)
                } else {
                    if store.busy { ProgressView() }
                    Text(queueSummary ?? label(store.status)).lineLimit(1)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if store.canCancel {
                Button(label("Cancel")) { store.stop() }
            }
        }.font(.caption).padding(12)
    }

    private var enteredCommit: String {
        customCommit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var cloudFavorite: URL? {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/IPA jeux switch")
        return FileManager.default.fileExists(atPath: folder.path) ? folder : nil
    }

    private func option<Value>(_ path: WritableKeyPath<BuildOptions, Value>) -> Binding<Value> {
        Binding(get: { store.options[keyPath: path] }, set: { setOption(path, $0) })
    }

    private func setOption<Value>(_ path: WritableKeyPath<BuildOptions, Value>, _ value: Value) {
        var options = store.options
        options[keyPath: path] = value
        store.updateOptions(options)
    }

    private func panel(folders: Bool, multiple: Bool) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseFiles = !folders
        panel.canChooseDirectories = folders
        panel.allowsMultipleSelection = multiple
        return panel
    }

    private func selectGameFiles() {
        let panel = panel(folders: false, multiple: true)
        panel.allowedContentTypes = Builder.packages.compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK else { return }
        let selected = panel.urls
        if inputs.first.map({ (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }) == true {
            inputs = []
        }
        for file in selected where !inputs.contains(file) { inputs.append(file) }
        if gameName.isEmpty, let first = inputs.first {
            let stem = first.deletingPathExtension().lastPathComponent
            gameName = stem.components(separatedBy: " [").first ?? stem
        }
    }

    private func selectGameFolder() {
        let panel = panel(folders: true, multiple: false)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        inputs = [url]
        if gameName.isEmpty { gameName = url.lastPathComponent }
    }

    private func locateRecovery(_ pending: DeferredExport) {
        let panel = panel(folders: true, multiple: false)
        panel.prompt = label("Recover export")
        if panel.runModal() == .OK, let directory = panel.url {
            store.recoverDeferredExport(pending.id, at: directory)
        }
    }

    private func chooseDestination() {
        let panel = panel(folders: true, multiple: false)
        if !store.options.destination.isEmpty { panel.directoryURL = URL(fileURLWithPath: store.options.destination) }
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url { setOption(\.destination, url.path) }
    }

}
