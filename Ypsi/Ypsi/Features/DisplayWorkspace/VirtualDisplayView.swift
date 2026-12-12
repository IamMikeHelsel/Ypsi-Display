import CoreGraphics
import SwiftUI

struct VirtualDisplayView: View {
    @ObservedObject var workspace: DisplayWorkspace
    @State private var name = "Ypsi Studio"
    @State private var size = Size.fullHD
    @State private var refreshRate = 60
    @State private var customWidth = "1920"
    @State private var customHeight = "1080"
    @State private var confirmingRemoval = false
    @State private var confirmingLayout: [DisplayInfo]?

    private enum Size: CaseIterable {
        case hd, laptop, fullHD, wide, custom

        var dimensions: (Int, Int)? {
            switch self {
            case .hd: (1280, 720)
            case .laptop: (1440, 900)
            case .fullHD: (1920, 1080)
            case .wide: (2560, 1440)
            case .custom: nil
            }
        }

        var title: String {
            guard let (width, height) = dimensions else { return "Custom" }
            return "\(width) × \(height)"
        }
    }

    private var request: Result<VirtualDisplayRequest, Error> {
        let (width, height) = size.dimensions ?? (Int(customWidth) ?? 0, Int(customHeight) ?? 0)
        return Result {
            try VirtualDisplayRequest(
                name: name, width: width, height: height, refreshRate: refreshRate)
        }
    }

    private var store: VirtualDisplayStore { workspace.virtualDisplay }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let notice = store.notice {
                Label(notice, systemImage: "info.circle").foregroundStyle(.secondary)
            }
            if let display = store.screen {
                activeDisplay(display)
            } else if store.displayID != nil {
                if store.isBusy {
                    ProgressView("Checking virtual display…")
                } else if store.restorationPending {
                    Button("Retry restore") { workspace.removeVirtualDisplay() }
                } else {
                    Text(
                        "The display could not be verified. Move your windows before retrying removal."
                    )
                    Button("Retry removal") { workspace.removeVirtualDisplay() }
                }
            } else if store.isAvailable {
                createDisplay
            } else {
                ContentUnavailableView(
                    "Virtual display unavailable", systemImage: "display",
                    description: Text(VirtualDisplayError.unavailable.localizedDescription))
            }
            if let layout = store.repairedLayout {
                Button(
                    store.screen == nil ? "Keep current layout…" : "Keep current layout and remove…"
                ) {
                    confirmingLayout = layout
                }
            }
        }
        .disabled(workspace.hasPendingChange)
        .confirmationDialog(
            "Keep the current layout?",
            isPresented: Binding(
                get: { confirmingLayout != nil },
                set: { if !$0 { confirmingLayout = nil } }),
            titleVisibility: .visible, presenting: confirmingLayout
        ) { layout in
            Button(
                store.screen == nil ? "Keep current layout" : "Keep current layout and remove",
                role: .destructive
            ) {
                workspace.removeVirtualDisplay(keeping: layout)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            if store.screen == nil {
                Text("Ypsi will keep the current display settings and discard the previous layout.")
            } else {
                Text(
                    "Move your windows first. Ypsi will remove the virtual display and discard the saved layout from before its creation."
                )
            }
        }
    }

    @ViewBuilder private var createDisplay: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add a HiDPI desktop").font(.title2.weight(.semibold))
            Text(
                "Give a presentation or a screen share its own desktop. You can mirror it to a connected display after creation."
            )
            .foregroundStyle(.secondary)
        }
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                if case .success(let request) = request {
                    preview(
                        title: "HiDPI · 2×",
                        points: "\(request.width) × \(request.height)",
                        pixels: "\(request.width * 2) × \(request.height * 2)",
                        ratio: CGFloat(request.width) / CGFloat(request.height))
                } else if case .failure(let error) = request {
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary).frame(minHeight: 96)
                }
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                    GridRow {
                        Text("Name")
                        TextField("Display name", text: $name).textFieldStyle(.roundedBorder)
                    }
                    GridRow {
                        Text("Looks like")
                        Picker("Logical size", selection: $size) {
                            ForEach(Size.allCases, id: \.self) { Text($0.title).tag($0) }
                        }.labelsHidden()
                    }
                    if size == .custom {
                        GridRow {
                            Text("Points")
                            HStack {
                                TextField("Width", text: $customWidth)
                                Text("×")
                                TextField("Height", text: $customHeight)
                            }.textFieldStyle(.roundedBorder)
                        }
                    }
                    GridRow {
                        Text("Refresh rate")
                        Picker("Refresh rate", selection: $refreshRate) {
                            ForEach(VirtualDisplayRequest.refreshRates, id: \.self) { rate in
                                Text("\(rate) Hz").tag(rate)
                            }
                        }.labelsHidden().pickerStyle(.segmented)
                    }
                }
                HStack {
                    if store.isBusy {
                        ProgressView().controlSize(.small)
                        Text("Checking display…").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Create display") {
                        if case .success(let request) = request {
                            Task { await workspace.createVirtualDisplay(request) }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled((try? request.get()) == nil)
                }
            }.padding(8)
        }
        Text(
            "The display extends your desktop until you remove it or quit Ypsi. Save and apply setups with the virtual display removed."
        )
        .font(.callout).foregroundStyle(.secondary)
    }

    private func preview(title: String, points: String, pixels: String, ratio: CGFloat) -> some View
    {
        HStack(spacing: 16) {
            Color.clear.aspectRatio(ratio, contentMode: .fit)
                .overlay { TwilightArtwork.image.resizable().scaledToFill() }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6).strokeBorder(
                        .black.opacity(0.8), lineWidth: 3)
                )
                .frame(width: 146, height: 96)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline).lineLimit(2)
                Text(points + " points").monospacedDigit()
                Text(pixels + " pixels").font(.callout).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func activeDisplay(_ display: DisplayInfo) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                preview(
                    title: display.name, points: display.currentPointSizeDescription,
                    pixels: display.resolutionDescription,
                    ratio: display.currentPointSize.width / max(1, display.currentPointSize.height))
                Divider()
                HStack {
                    if let rate = display.refreshRateLabel {
                        Label("Connected · \(rate)", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Refresh rate unavailable").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(
                        store.restorationPending ? "Retry restore…" : "Remove display…",
                        role: .destructive
                    ) { confirmingRemoval = true }
                    .confirmationDialog(
                        "Remove “\(display.name)”?", isPresented: $confirmingRemoval,
                        titleVisibility: .visible
                    ) {
                        Button("Remove display", role: .destructive) {
                            workspace.removeVirtualDisplay()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        if store.restorationPending {
                            Text(
                                "Move your windows first. Ypsi will retry the original layout before removing this display."
                            )
                        } else {
                            Text(
                                "Move any windows you need first. If this display is main or mirrored, Ypsi will restore the previous layout."
                            )
                        }
                    }
                }
            }.padding(8)
        }
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("Mirror this desktop").font(.headline)
                if display.mirrorSourceID != 0 {
                    Text(
                        "This desktop is showing another screen. Extend it before mirroring it elsewhere."
                    )
                    Button("Extend desktop") { workspace.mirror(display.id, source: nil) }
                } else {
                    ForEach(workspace.displays.filter { $0.id != display.id }) { target in
                        let isMirrored = target.mirrorSourceID == display.id
                        HStack {
                            Label(
                                target.name,
                                systemImage: target.isBuiltIn ? "laptopcomputer" : "display")
                            Spacer()
                            Button(isMirrored ? "Stop mirroring" : "Mirror here") {
                                workspace.mirror(target.id, source: isMirrored ? nil : display.id)
                            }
                            .disabled(!isMirrored && target.mirrorSourceID != 0)
                            .accessibilityLabel(
                                isMirrored
                                    ? "Stop mirroring on \(target.name)"
                                    : "Mirror on \(target.name)")
                        }
                    }
                }
                Text("Mirroring changes revert after 15 seconds unless you keep them.")
                    .font(.callout).foregroundStyle(.secondary)
            }.padding(8)
        }
        Text(
            "Ypsi removes the virtual display on quit. If it’s main or mirrored, Ypsi restores the layout from before you created it."
        )
        .font(.callout).foregroundStyle(.secondary)
    }
}
