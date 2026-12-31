import AppKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

struct SetupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct SetupLibraryView: View {
    @ObservedObject var workspace: DisplayWorkspace
    @State private var name = ""
    @State private var importing = false
    @State private var exporting = false
    @State private var document = SetupDocument(data: Data())
    @State private var renaming: DisplaySetup?
    @State private var newName = ""
    @State private var updating: DisplaySetup?
    @State private var deletion: DisplaySetup?

    private var canCapture: Bool {
        !workspace.hasPendingChange && !workspace.displays.isEmpty
            && workspace.virtualDisplay.displayID == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if workspace.virtualDisplay.displayID != nil {
                Label(
                    "Remove the temporary display to save or preview a setup.",
                    systemImage: "info.circle")
            }
            Text(
                "Save resolution, refresh rate, arrangement, mirroring, dimming and warmth together."
            )
            .font(.callout).foregroundStyle(.secondary)
            HStack {
                TextField("Setup name, e.g. Focus", text: $name).textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                Button("Save current", action: save)
                    .disabled(
                        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !canCapture)
            }
            if workspace.setups.isEmpty {
                ContentUnavailableView(
                    "No saved setups", systemImage: "rectangle.stack",
                    description: Text("Adjust your displays, then save the current setup."))
            }
            ForEach(Array(workspace.setups.enumerated()), id: \.element.id) { index, setup in
                setupCard(setup, index: index)
            }
            HStack {
                Button("Import…", systemImage: "square.and.arrow.down") { importing = true }
                Button("Export…", systemImage: "square.and.arrow.up") {
                    do {
                        document = SetupDocument(data: try workspace.exportSetups())
                        exporting = true
                    } catch { workspace.errorMessage = error.localizedDescription }
                }.disabled(workspace.setups.isEmpty)
            }
            Text(
                "You have 15 seconds to keep a setup. All saved displays must be connected. Imported setups wait for you to apply them."
            )
            .font(.caption).foregroundStyle(.secondary)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= SetupBackup.maximumBytes else { throw WorkspaceError.backupTooLarge }
                workspace.importSetups(try Data(contentsOf: url))
            } catch { workspace.errorMessage = error.localizedDescription }
        }
        .fileExporter(
            isPresented: $exporting, document: document, contentType: .json,
            defaultFilename: "Ypsi Setups"
        ) { result in
            if case .failure(let error) = result {
                workspace.errorMessage = error.localizedDescription
            }
        }
        .alert("Rename setup", isPresented: showing($renaming), presenting: renaming) { setup in
            TextField("Setup name", text: $newName)
            Button("Rename") { workspace.renameSetup(setup, to: newName) }
                .disabled((try? DisplaySetup.title(newName)) == nil)
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Enter a name with up to 80 characters.")
        }
        .confirmationDialog(
            "Update “\(updating?.name ?? "")”?",
            isPresented: showing($updating), titleVisibility: .visible, presenting: updating
        ) { setup in
            Button("Replace saved settings", role: .destructive) {
                workspace.updateSetup(setup)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(
                "This replaces the saved displays, arrangement and appearance with your current settings."
            )
        }
        .confirmationDialog(
            "Delete “\(deletion?.name ?? "")”?",
            isPresented: showing($deletion), titleVisibility: .visible, presenting: deletion
        ) { setup in
            Button("Delete setup", role: .destructive) { workspace.removeSetup(setup) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func setupCard(_ setup: DisplaySetup, index: Int) -> some View {
        let status = workspace.setupStatus(for: setup)
        return GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "rectangle.stack.fill").foregroundStyle(.tint)
                    Text(setup.name).font(.headline).lineLimit(2)
                    if status == .active {
                        Label("Current", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .fixedSize()
                    }
                    Spacer()
                    if let shortcut = workspace.setupShortcut(for: setup) {
                        Text(shortcut).font(.callout).foregroundStyle(.secondary).fixedSize()
                    }
                    Menu {
                        if workspace.setups.count > 1 {
                            Button("Move Up", systemImage: "arrow.up") {
                                workspace.moveSetup(setup, direction: .up)
                            }
                            .disabled(index == 0)
                            Button("Move Down", systemImage: "arrow.down") {
                                workspace.moveSetup(setup, direction: .down)
                            }
                            .disabled(index == workspace.setups.count - 1)
                            Divider()
                        }
                        Button("Rename…") {
                            newName = setup.name
                            renaming = setup
                        }
                        Button("Update from current…") { updating = setup }
                            .disabled(!canCapture)
                        Divider()
                        Button("Delete setup…", role: .destructive) { deletion = setup }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("Options for \(setup.name)")
                }
                ForEach(setup.displays, id: \.identity) { display in
                    let rate =
                        display.mode.refreshRate.map { DisplayMode.formatRefreshRate($0) } ?? "Auto"
                    let brightness = Int((display.appearance.brightness * 100).rounded())
                    let warmth = Int((display.appearance.warmth * 100).rounded())
                    Text(
                        verbatim:
                            "\(display.name) · \(display.mode.pointWidth) × \(display.mode.pointHeight) · \(rate) · \(brightness)% brightness · \(warmth)% warmth"
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
                Button("Preview setup") { workspace.applySetup(setup) }
                    .disabled(!status.canPreview)
                if let reason = status.unavailableReason {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func showing(_ item: Binding<DisplaySetup?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private func save() {
        guard canCapture, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        let count = workspace.setups.count
        workspace.saveSetup(named: name)
        if workspace.setups.count > count { name = "" }
    }
}

struct ArrangementView: View {
    @ObservedObject var workspace: DisplayWorkspace
    let display: DisplayInfo
    @State private var reference: CGDirectDisplayID?

    private var candidates: [DisplayInfo] {
        workspace.displays.filter { $0.id != display.id && $0.mirrorSourceID == 0 }
    }
    private var referenceID: CGDirectDisplayID? {
        candidates.first(where: { $0.id == reference })?.id ?? candidates.first?.id
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Arrangement", systemImage: "rectangle.3.group")
                    .font(.subheadline.weight(.medium))
                DisplayMap(displays: workspace.displays, selected: workspace.selectedDisplayID) {
                    workspace.selectedDisplayID = $0
                }
                .frame(height: 140)
                if let referenceID {
                    Picker(
                        "Relative to",
                        selection: Binding(get: { referenceID }, set: { reference = $0 })
                    ) {
                        ForEach(candidates) { Text($0.name).tag($0.id) }
                    }
                    HStack {
                        ForEach(DisplayPlacement.allCases) { placement in
                            Button(placement.rawValue) {
                                workspace.place(display.id, relativeTo: referenceID, at: placement)
                            }.frame(maxWidth: .infinity)
                        }
                    }.disabled(display.mirrorSourceID != 0)
                    HStack {
                        Button(display.mirrorSourceID == 0 ? "Mirror display" : "Extend desktop") {
                            workspace.mirror(
                                display.id, source: display.mirrorSourceID == 0 ? referenceID : nil)
                        }
                        Button("Match workspace size") {
                            if let other = candidates.first(where: { $0.id == referenceID }) {
                                workspace.controller(for: display)?.matchScale(to: other)
                            }
                        }.help(
                            "Choose the nearest HiDPI logical width. Physical text size depends on the monitor."
                        )
                    }
                }
                Button("Use as main display") { workspace.makeMain(display.id) }
                    .disabled(display.isMainDisplay || display.mirrorSourceID != 0)
            }.padding(8)
        }
    }
}

private struct DisplayMap: View {
    let displays: [DisplayInfo]
    let selected: CGDirectDisplayID?
    let select: (CGDirectDisplayID) -> Void

    var body: some View {
        GeometryReader { geometry in
            let union = displays.reduce(CGRect.null) { $0.union($1.bounds) }
            let scale = min(
                (geometry.size.width - 24) / max(union.width, 1),
                (geometry.size.height - 24) / max(union.height, 1))
            ZStack(alignment: .topLeading) {
                ForEach(Array(displays.enumerated()), id: \.element.id) { index, display in
                    Button {
                        select(display.id)
                    } label: {
                        VStack(spacing: 3) {
                            if display.isMainDisplay {
                                Capsule().fill(.white.opacity(0.7)).frame(height: 3).padding(
                                    .horizontal, 12)
                            }
                            Text("\(index + 1)").font(.headline)
                            Text(display.name).font(.caption2).lineLimit(1)
                        }
                        .padding(6)
                        .frame(
                            width: max(50, display.bounds.width * scale - 4),
                            height: max(40, display.bounds.height * scale - 4)
                        )
                        .background(
                            display.id == selected
                                ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8).stroke(
                                display.id == selected ? Color.accentColor : .secondary.opacity(0.3)
                            ))
                    }
                    .buttonStyle(.plain)
                    .offset(
                        x: (display.bounds.minX - union.minX) * scale + 12,
                        y: (display.bounds.minY - union.minY) * scale + 12
                    )
                    .accessibilityLabel("Select \(display.name)")
                }
            }
        }
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct DisplayDiagnosticsView: View {
    let display: DisplayInfo
    let modeCount: Int

    var body: some View {
        DisclosureGroup("Display details") {
            VStack(alignment: .leading, spacing: 7) {
                LabeledContent("Rendered pixels", value: display.resolutionDescription)
                LabeledContent("Effective workspace", value: display.currentPointSizeDescription)
                LabeledContent(
                    "Refresh", value: display.refreshRateLabel ?? "Automatic / not reported")
                LabeledContent("Color space", value: display.colorSpaceName ?? "Not reported")
                LabeledContent("Available modes", value: "\(modeCount)")
                LabeledContent("Type", value: display.isBuiltIn ? "Built-in" : "External")
                LabeledContent(
                    "HDR headroom",
                    value: String(format: "%.1f× reported potential", display.potentialHDRHeadroom))
                Text("Display identity: \(display.settingsKey)").textSelection(.enabled)
                    .font(.caption2).foregroundStyle(.secondary)
                Button("Open macOS Display Settings…") { openDisplaySettings() }
            }.font(.caption).padding(.top, 8)
        }
        .font(.caption)
    }
}

struct NoticeDisclosure: View {
    static let hardware = NoticeDisclosure("Hardware risks and EULA", file: "EULA.txt")
    static let license = NoticeDisclosure("MIT License", file: "LICENSE")

    private let title: String
    let text: String?

    private init(_ title: String, file: String) {
        self.title = title
        text = Bundle.main.url(forResource: file, withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    var body: some View {
        DisclosureGroup(title) {
            if let text, !text.isEmpty {
                // Let each paragraph wrap to fit the current window width.
                let paragraphs = text.components(separatedBy: "\n\n")
                    .map { $0.replacingOccurrences(of: "\n", with: " ") }
                Text(verbatim: paragraphs.joined(separator: "\n\n"))
                    .font(.body).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.top, 8)
            } else {
                Text("Ypsi couldn’t read this document. Reinstall the app to restore it.")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout.weight(.medium))
    }
}

struct WorkspaceSettingsView: View {
    @ObservedObject var workspace: DisplayWorkspace
    @StateObject private var login = LoginLaunchSettings()
    @State private var copiedToken = 0
    @State private var copiedReport = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(AppConfiguration.buildLabel())
                    .font(.headline)
                    .textSelection(.enabled)
                Spacer()
                if let url = AppConfiguration.releaseHistoryURL {
                    Link(destination: url) {
                        Label("Release history", systemImage: "arrow.up.right.square")
                    }
                    .help("View Ypsi releases on GitHub")
                }
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: Binding(get: { login.registered }, set: login.setRegistered)) {
                        Text("Launch Ypsi at login")
                        if login.needsApproval {
                            Text("Ypsi won’t start at login until you approve it.")
                        }
                    }
                    if login.needsApproval {
                        Button("Open Login Items…") { login.openApprovalSettings() }
                    }
                    if let error = login.errorMessage {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                    Divider()
                    Toggle(
                        "Link dimming and warmth across displays",
                        isOn: Binding(
                            get: { workspace.preferences.linkAppearance }, set: workspace.setLinked)
                    )
                    Text("When linked, moving either slider updates every connected display.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(8)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    NoticeDisclosure.hardware
                    Divider()
                    NoticeDisclosure.license
                }.padding(8)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(
                        "Enable global brightness shortcuts",
                        isOn: Binding(
                            get: { workspace.preferences.shortcutsEnabled },
                            set: workspace.setShortcutsEnabled))
                    LabeledContent("Brighter", value: DisplayHotkeys.Action.increase.chord)
                    LabeledContent("Dimmer", value: DisplayHotkeys.Action.decrease.chord)
                    LabeledContent(
                        "Reset dimming & warmth", value: DisplayHotkeys.Action.reset.chord)
                    Text(
                        "Controls the display under your pointer, or all displays when linked. No Accessibility permission is needed."
                    )
                    .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    Toggle(
                        "Enable global preview shortcuts",
                        isOn: Binding(
                            get: { workspace.preferences.previewShortcutsEnabled },
                            set: workspace.setPreviewShortcutsEnabled))
                    LabeledContent(
                        "Previous starred resolution",
                        value: DisplayHotkeys.Action.previousFavorite.chord)
                    LabeledContent(
                        "Next starred resolution", value: DisplayHotkeys.Action.nextFavorite.chord)
                    ForEach(workspace.setups.prefix(DisplayHotkeys.Action.setupKeys.count)) {
                        setup in
                        if let shortcut = workspace.setupShortcut(for: setup) {
                            LabeledContent(setup.name, value: shortcut).lineLimit(1)
                        }
                    }
                    Text(
                        "Cycle resolutions on the display under your pointer. ⌃⌥⌘ 1–3 preview the first three setups in library order. Keep a change within 15 seconds."
                    )
                    .font(.caption).foregroundStyle(.secondary)
                    if let error = workspace.shortcutError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }.font(.callout).padding(8)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label("About Ypsi", systemImage: "info.circle").font(.headline)
                    Text(
                        "Setups, favorites and preferences stay on this Mac. Exported setups include display identifiers."
                    )
                    Text(
                        "On Apple silicon, choose Check controls to read a compatible external monitor’s backlight, contrast, volume, mute and input. Availability depends on the monitor and connection."
                    )
                    Text(
                        "Virtual displays use undocumented macOS features that can change with system updates."
                    )
                    HStack {
                        Button(
                            copiedReport ? "Copied" : "Copy support report",
                            systemImage: copiedReport ? "checkmark" : "doc.on.doc"
                        ) {
                            let report = workspace.supportReport()
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(report.formattedText, forType: .string)
                            copiedReport = true
                            copiedToken += 1
                        }
                        Button("Open Display Settings…") { openDisplaySettings() }
                    }
                    .task(id: copiedToken) {
                        guard copiedToken > 0 else { return }
                        try? await Task.sleep(for: .seconds(2.5))
                        if !Task.isCancelled { copiedReport = false }
                    }
                    DisclosureGroup("Preview support report") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: workspace.supportReport().formattedText)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(
                                "Omits serial numbers, display IDs, display names, "
                                    + "setup names, and file paths."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.top, 6)
                    }
                }.font(.callout).foregroundStyle(.secondary).padding(8)
            }
        }.onAppear { login.refresh() }
    }
}
