import AppKit
import SwiftUI

enum WorkspacePage: String, CaseIterable, Identifiable {
    case display = "Display"
    case setups = "Setups"
    case arrangement = "Arrangement"
    case virtual = "Virtual display"
    case settings = "Settings"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .display: "display"
        case .setups: "rectangle.stack"
        case .arrangement: "rectangle.3.group"
        case .virtual: "display.2"
        case .settings: "gearshape"
        }
    }
}

private enum Destination: Hashable {
    case screen(CGDirectDisplayID)
    case page(WorkspacePage)
}

struct ContentView: View {
    @ObservedObject var workspace: DisplayWorkspace
    @Binding var page: WorkspacePage

    private var selection: Binding<Destination?> {
        Binding {
            if page == .display, let display = workspace.selectedDisplay {
                return .screen(display.id)
            }
            return .page(page)
        } set: { destination in
            switch destination {
            case .screen(let id):
                workspace.selectedDisplayID = id
                page = .display
            case .page(let selected):
                page = selected
            case nil: break
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                Section("Displays") {
                    ForEach(workspace.displays) { display in
                        HStack(spacing: 9) {
                            Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(display.name).lineLimit(1).fontWeight(.medium)
                                Text(role(display)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                        .tag(Destination.screen(display.id))
                        .help(display.name)
                    }
                    if workspace.displays.isEmpty {
                        Label("No displays", systemImage: "display").tag(Destination.page(.display))
                    }
                }
                Section("Workspace") {
                    ForEach(WorkspacePage.allCases.filter { $0 != .display }) { item in
                        Label(item.rawValue, systemImage: item.symbol)
                            .padding(.vertical, 4)
                            .tag(Destination.page(item))
                    }
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 34, height: 34)
                        .accessibilityHidden(true)
                    Text("Ypsi").font(.title3.weight(.semibold))
                    Spacer()
                    AppOptions(workspace: workspace)
                }.padding(14)
            }
            .navigationSplitViewColumnWidth(min: 176, ideal: 202, max: 260)
        } detail: {
            VStack(spacing: 0) {
                WorkspaceFeedback(workspace: workspace).padding(.horizontal, 22)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch page {
                        case .display: displayControls
                        case .setups: SetupLibraryView(workspace: workspace)
                        case .settings: WorkspaceSettingsView(workspace: workspace)
                        case .virtual: VirtualDisplayView(workspace: workspace)
                        case .arrangement: arrangement
                        }
                    }
                    .groupBoxStyle(WorkspaceBoxStyle())
                    .frame(maxWidth: 750, alignment: .leading)
                    .padding(22)
                    .frame(maxWidth: .infinity)
                }
                .id(page)
            }
            .frame(minWidth: 470, minHeight: 450)
            .navigationTitle(page == .display ? "Displays" : page.rawValue)
            .toolbar {
                ToolbarItemGroup {
                    if workspace.displays.count > 1 {
                        Button("Identify", systemImage: "number.square") {
                            workspace.identifyDisplays()
                        }
                        .help("Show the display number on each screen")
                    }
                    Button("Refresh", systemImage: "arrow.clockwise") { workspace.refresh() }
                        .help("Refresh connected displays")
                        .keyboardShortcut("r")
                }
            }
        }
        .frame(minWidth: 700, minHeight: 530)
    }

    private func role(_ display: DisplayInfo) -> String {
        let number = (workspace.displays.firstIndex { $0.id == display.id } ?? 0) + 1
        let role =
            if workspace.virtualDisplay.owns(display) { "Virtual" } else if display.isMainDisplay {
                "Main display"
            } else if display.mirrorSourceID != 0 { "Mirrored" } else { "Extended" }
        return "\(number) · \(role)"
    }

    @ViewBuilder private var arrangement: some View {
        if let display = workspace.selectedDisplay, workspace.displays.count > 1 {
            DisplaySelector(workspace: workspace, display: display)
            ArrangementView(workspace: workspace, display: display)
                .disabled(workspace.hasPendingChange)
            Text("Changes revert after 15 seconds unless you keep them.")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            ContentUnavailableView {
                Label("Add a second display", systemImage: "display.2")
            } description: {
                Text("Connect a monitor or create a virtual display to arrange your desktop.")
            } actions: {
                Button("Virtual display") { page = .virtual }
            }
        }
    }

    @ViewBuilder private var displayControls: some View {
        if let display = workspace.selectedDisplay,
            let controller = workspace.controller(for: display)
        {
            Group {
                ScreenBanner(display: display, role: role(display))
                AppearanceControls(workspace: workspace, display: display)
                GroupBox {
                    ModePickerView(viewModel: controller).padding(8)
                }
                .disabled(workspace.hasPendingChange && !controller.showingConfirmation)
                if let hardware = workspace.hardwareController(for: display) {
                    DisclosureGroup("Monitor controls") {
                        HardwareControlView(store: hardware)
                            .disabled(workspace.hasPendingChange)
                            .padding(.top, 6)
                    }
                    .id(ObjectIdentifier(hardware))
                }
                if workspace.canRestore(display) {
                    Toggle(
                        "Restore this display’s settings on reconnect",
                        isOn: Binding(
                            get: { workspace.preference(for: display).restoreOnConnect },
                            set: { workspace.setRestoreOnConnect($0, for: display) })
                    )
                    .disabled(workspace.hasPendingChange)
                    .help(
                        "Restore the confirmed mode and software appearance. Monitor controls stay unchanged."
                    )
                }
                DisplayDiagnosticsView(display: display, modeCount: controller.allModes.count)
            }
            .id(ObjectIdentifier(controller))
        } else {
            ContentUnavailableView(
                "No displays found", systemImage: "display",
                description: Text("Connect a display, then select Refresh."))
        }
    }
}

enum TwilightArtwork {
    static let source = Bundle.main.url(forResource: "Twilight", withExtension: "jpg")
        .flatMap { NSImage(contentsOf: $0) }
    static var image: Image {
        Image(nsImage: source ?? NSApp.applicationIconImage)
    }
}

private struct ScreenBanner: View {
    let display: DisplayInfo
    let role: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(role).font(.callout.weight(.medium)).opacity(0.9)
            Text(display.name).font(.system(size: 25, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.65)
            Text(
                [
                    display.currentPointSizeDescription, display.refreshRateLabel,
                    display.uiScale > 1 ? "HiDPI" : nil,
                ].compactMap { $0 }.joined(separator: "  ·  ")
            )
            .font(.callout.weight(.medium)).monospacedDigit()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, minHeight: 122, alignment: .leading)
        .background {
            GeometryReader { geometry in
                TwilightArtwork.image.resizable().scaledToFill()
                    .frame(
                        width: geometry.size.width, height: geometry.size.height,
                        alignment: Alignment(horizontal: .center, vertical: .bottom)
                    )
                    .offset(y: geometry.size.width * 0.09)
                    .overlay(
                        LinearGradient(
                            colors: [.black.opacity(0.69), .clear],
                            startPoint: .leading, endPoint: UnitPoint(x: 0.66, y: 0.5)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct WorkspaceBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(7)
            .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.1)))
    }
}

struct DisplaySelector: View {
    @ObservedObject var workspace: DisplayWorkspace
    let display: DisplayInfo

    var body: some View {
        Picker(
            "Display",
            selection: Binding(get: { display.id }, set: { workspace.selectedDisplayID = $0 })
        ) {
            ForEach(Array(workspace.displays.enumerated()), id: \.element.id) { index, screen in
                Text("\(index + 1) · \(screen.name)\(screen.isMainDisplay ? " (Main)" : "")")
                    .tag(screen.id)
            }
        }
    }
}

struct AppearanceControls: View {
    @ObservedObject var workspace: DisplayWorkspace
    let display: DisplayInfo
    var compact = false

    var body: some View {
        if display.mirrorSourceID != 0 {
            GroupBox {
                HStack {
                    Label("Appearance follows the mirrored screen.", systemImage: "display.2")
                    Spacer()
                    if let source = workspace.displays.first(where: {
                        $0.id == display.mirrorSourceID
                    }) {
                        Button("Select source") { workspace.selectedDisplayID = source.id }
                            .help(source.name)
                    }
                }.padding(8)
            }
        } else {
            controls
        }
    }

    private var controls: some View {
        let appearance = workspace.appearance(for: display.id)
        return GroupBox {
            VStack(alignment: .leading, spacing: compact ? 10 : 13) {
                HStack {
                    Text("Appearance").font(.headline)
                    Spacer()
                    if workspace.displays.count > 1 {
                        Toggle(
                            "Link displays",
                            isOn: Binding(
                                get: { workspace.preferences.linkAppearance },
                                set: workspace.setLinked)
                        )
                        .toggleStyle(.switch).controlSize(.small)
                    }
                    Button("Reset all", action: workspace.resetAppearance)
                        .buttonStyle(.link)
                        .help("Reset dimming and warmth on every display")
                }
                slider(
                    "Brightness", value: appearance.brightness, range: 0.15...1,
                    symbol: "sun.max.fill", tint: .accentColor
                ) {
                    workspace.setBrightness($0, for: display.id)
                }
                slider(
                    "Warmth", value: appearance.warmth, range: 0...1,
                    symbol: "sun.haze.fill", tint: .orange
                ) {
                    workspace.setWarmth($0, for: display.id)
                }
                HStack(spacing: 6) {
                    ForEach(AppearancePreset.allCases) { preset in
                        presetButton(preset, active: preset.matches(appearance))
                    }
                }
                if !compact {
                    Text("Dims and tints the image. The monitor backlight stays unchanged.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }.padding(8)
        }.disabled(workspace.hasPendingChange)
    }

    @ViewBuilder
    private func presetButton(_ preset: AppearancePreset, active: Bool) -> some View {
        let button = Button {
            workspace.applyAppearancePreset(preset, for: display.id)
        } label: {
            Label(preset.rawValue, systemImage: preset.symbol)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .controlSize(.small)
        .help(preset.summary)
        .accessibilityAddTraits(active ? .isSelected : [])
        if active {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private func slider(
        _ title: String, value: Double, range: ClosedRange<Double>,
        symbol: String, tint: Color, set: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 20)
                .accessibilityHidden(true)
            Text(title).frame(width: 72, alignment: .leading)
            Slider(value: Binding(get: { value }, set: set), in: range)
                .tint(tint)
                .accessibilityLabel(title)
                .accessibilityValue("\(Int((value * 100).rounded())) percent")
            Text("\(Int((value * 100).rounded()))%").monospacedDigit()
                .frame(width: 41, alignment: .trailing)
        }
    }
}

struct AppOptions: View {
    @ObservedObject var workspace: DisplayWorkspace

    var body: some View {
        Menu {
            Button("Refresh displays", action: workspace.refresh)
            Button("Reset dimming & warmth", action: workspace.resetAppearance)
            Button("Display Settings…", action: openDisplaySettings)
            Divider()
            Button("Quit Ypsi") { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3)
        }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("App options")
    }
}

struct WorkspaceFeedback: View {
    @ObservedObject var workspace: DisplayWorkspace
    @State private var confirmingDiscard = false

    var body: some View {
        VStack(spacing: 8) {
            if workspace.hasInterruptedPreview {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Unfinished display change", systemImage: "arrow.uturn.backward.circle")
                        .font(.headline)
                    Text(
                        workspace.canRestoreInterruptedPreview
                            ? "Reconnect the original screens to restore their previous settings."
                            : "Ypsi couldn’t read the recovery copy. Check your displays in System Settings before discarding it."
                    )
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Discard…") { confirmingDiscard = true }
                            .confirmationDialog(
                                "Discard the recovery copy?", isPresented: $confirmingDiscard,
                                titleVisibility: .visible
                            ) {
                                Button("Discard copy", role: .destructive) {
                                    workspace.discardInterruptedPreview()
                                }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text(
                                    "Your current settings will stay in place. Ypsi won’t be able to restore this copy later."
                                )
                            }
                        Spacer()
                        if workspace.canRestoreInterruptedPreview {
                            Button("Restore", action: workspace.restoreInterruptedPreview)
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button("Display Settings…", action: openDisplaySettings)
                        }
                    }
                }
                .padding(12)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            if let name = workspace.previewName {
                ConfirmationBanner(
                    title: "Keep “\(name)”?", seconds: workspace.secondsRemaining,
                    keep: workspace.confirmConfiguration, revert: workspace.revertConfiguration,
                    acceptCurrent: workspace.acceptCurrentLayoutAfterFailure)
            }
            ForEach(workspace.displays) { display in
                if let controller = workspace.controller(for: display) {
                    if controller.showingConfirmation {
                        ConfirmationBanner(
                            title: "Keep settings for \(display.name)?",
                            seconds: controller.confirmationSecondsRemaining,
                            keep: controller.confirmModeChange, revert: controller.revertModeChange,
                            acceptCurrent: controller.acceptCurrentModeAfterFailure)
                    }
                    if let error = controller.errorMessage {
                        message("\(display.name) · \(error)", isError: true) {
                            controller.errorMessage = nil
                        }
                    }
                }
            }
            if let error = workspace.errorMessage {
                message(error, isError: true) { workspace.errorMessage = nil }
            } else if let status = workspace.statusMessage, !workspace.hasPendingChange {
                message(status, isError: false) { workspace.statusMessage = nil }
                    .task(id: status) {
                        try? await Task.sleep(for: .seconds(5))
                        if !Task.isCancelled, workspace.statusMessage == status {
                            workspace.statusMessage = nil
                        }
                    }
            }
        }
    }

    private func message(_ text: String, isError: Bool, dismiss: @escaping () -> Void) -> some View
    {
        HStack(alignment: .top) {
            Image(systemName: isError ? "exclamationmark.triangle" : "checkmark.circle")
                .foregroundStyle(isError ? .orange : .green)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.plain).accessibilityLabel("Dismiss message")
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct ConfirmationBanner: View {
    let title: String
    let seconds: Int
    let keep: () -> Void
    let revert: () -> Void
    let acceptCurrent: () -> Void
    @State private var acceptingCurrent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if seconds > 0 {
                Label(title, systemImage: "timer").font(.headline).lineLimit(2)
                HStack {
                    Text("Reverting in \(seconds)s").font(.callout).monospacedDigit()
                    Spacer()
                    Button("Revert", action: revert)
                    Button("Keep", action: keep).buttonStyle(.borderedProminent)
                }
            } else {
                Label(
                    "Couldn’t verify the original settings", systemImage: "exclamationmark.triangle"
                )
                .font(.headline)
                HStack {
                    Button("Use current…") { acceptingCurrent = true }
                        .confirmationDialog(
                            "Keep the current settings instead?", isPresented: $acceptingCurrent,
                            titleVisibility: .visible
                        ) {
                            Button(
                                "Keep current settings", role: .destructive, action: acceptCurrent)
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text(
                                "Check each screen first. This ends recovery and discards the original settings."
                            )
                        }
                    Spacer()
                    Button("Retry Revert", action: revert).buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }
}

func openDisplaySettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
        NSWorkspace.shared.open(url)
    }
}
