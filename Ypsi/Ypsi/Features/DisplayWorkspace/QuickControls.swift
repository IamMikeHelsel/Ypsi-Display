import AppKit
import SwiftUI

struct QuickControls: View {
    @ObservedObject var workspace: DisplayWorkspace
    @Binding var page: WorkspacePage
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 34, height: 34).accessibilityHidden(true)
                Text("Ypsi").font(.title2.weight(.semibold))
                Spacer()
                if !workspace.setups.isEmpty {
                    Menu("Setups") {
                        ForEach(workspace.setups) { setup in
                            let status = workspace.setupStatus(for: setup)
                            Button {
                                workspace.applySetup(setup)
                            } label: {
                                if status == .active {
                                    Label(setup.name, systemImage: "checkmark")
                                } else {
                                    Text(setup.name)
                                }
                            }
                            .disabled(!status.canPreview)
                        }
                        Divider()
                        Button("Manage setups…") { show(.setups) }
                    }.menuStyle(.borderlessButton).fixedSize()
                }
                Button("Settings", systemImage: "gearshape") { show(.settings) }
                    .labelStyle(.iconOnly).help("Settings")
                AppOptions(workspace: workspace)
            }
            .buttonStyle(.borderless)
            WorkspaceFeedback(workspace: workspace)
            if let display = workspace.selectedDisplay,
                let controller = workspace.controller(for: display)
            {
                HStack {
                    Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                        .foregroundStyle(.secondary)
                    if workspace.displays.count > 1 {
                        DisplaySelector(workspace: workspace, display: display).labelsHidden()
                    } else {
                        Text(display.name).font(.headline).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                AppearanceControls(workspace: workspace, display: display, compact: true)
                GroupBox {
                    VStack(spacing: 10) {
                        HStack {
                            Text("Resolution")
                            Spacer()
                            Picker(
                                "Resolution",
                                selection: Binding(
                                    get: { controller.currentMode?.id ?? "" },
                                    set: { choice in
                                        if let mode = controller.allModes.first(where: {
                                            $0.id == choice
                                        }) {
                                            controller.applyFavorite(mode)
                                        }
                                    })
                            ) {
                                if let current = controller.currentMode {
                                    Text(current.quickLabel).tag(current.id)
                                } else {
                                    Text("Unavailable").tag("")
                                }
                                ForEach(controller.quickChoices) { mode in
                                    Text(mode.quickLabel).tag(mode.id)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                            .disabled(controller.quickChoices.isEmpty)
                            FavoriteButton(viewModel: controller)
                        }
                        if controller.refreshChoices.count > 1 {
                            RefreshPicker(viewModel: controller)
                        }
                        FavoriteStrip(viewModel: controller)
                    }.padding(8)
                }
                .disabled(workspace.hasPendingChange && !controller.showingConfirmation)
                HStack {
                    if workspace.displays.count > 1 {
                        Button("Identify", action: workspace.identifyDisplays).buttonStyle(.link)
                    }
                    Spacer()
                    Button("Open workspace") {
                        show(.display)
                    }.buttonStyle(.borderedProminent)
                }
            } else {
                Text("No displays found.").foregroundStyle(.secondary)
                HStack {
                    Button("Refresh", action: workspace.refresh)
                    Button("Open workspace") { show(.display) }
                }
            }
        }
        .padding(16)
        .frame(width: 368)
        .groupBoxStyle(WorkspaceBoxStyle())
    }

    private func show(_ destination: WorkspacePage) {
        page = destination
        openWindow(id: "workspace")
        NSApp.activate(ignoringOtherApps: true)
    }
}

extension DisplayMode {
    var quickLabel: String {
        "\(Int(pointSize.width)) × \(Int(pointSize.height))" + (isHiDPI ? " · HiDPI" : "")
    }
}

extension ModePickerViewModel {
    /// Keep the menu short. Favor starred sizes and offer the rest in the workspace.
    var quickChoices: [DisplayMode] {
        var seen: Set<String> = []
        if let currentMode { seen.insert(currentMode.quickLabel) }
        let limit = 6
        let nearby = groupedModes.indices.sorted { lhs, rhs in
            (abs(lhs - sliderIndex), lhs) < (abs(rhs - sliderIndex), rhs)
        }.map { groupedModes[$0].primaryMode }
        let options = (favorites + nearby).filter { seen.insert($0.quickLabel).inserted }
        return options.prefix(limit).sorted {
            ($0.pointSize.width, $0.pointSize.height) < ($1.pointSize.width, $1.pointSize.height)
        }
    }
}
