import SwiftUI

/// A drag previews a label locally. Only release may reconfigure the display.
/// The original group keys guard against a mode-list change under the pointer.
struct ScaleDraft {
    private(set) var position: Double?
    private var keys: [DisplayModeGroup.Key] = []

    mutating func update(_ position: Double, in groups: [DisplayModeGroup]) {
        if self.position == nil { keys = groups.map(\.key) }
        self.position = position
    }

    func choice(in groups: [DisplayModeGroup]) -> Int? {
        guard let position, position.isFinite, position >= 0, position < Double(groups.count),
            keys == groups.map(\.key)
        else { return nil }
        let index = Int(position.rounded())
        return groups.indices.contains(index) ? index : nil
    }

    mutating func finish(in groups: [DisplayModeGroup]) -> Int? {
        defer { self = ScaleDraft() }
        return choice(in: groups)
    }
}

extension DisplayMode {
    func matchesSearch(_ query: String) -> Bool {
        func normalized(_ value: String) -> String {
            value.lowercased().replacingOccurrences(of: "×", with: "x").filter { !$0.isWhitespace }
        }
        let term = normalized(query)
        if term.isEmpty { return true }
        let alias = pixelSize.width == 3840 || pixelSize.width == 4096 ? "4k" : ""
        return normalized("\(quickLabel) \(resolutionDescription) \(refreshLabel ?? "") \(alias)")
            .contains(term)
    }
}

struct ModePickerView: View {
    @ObservedObject var viewModel: ModePickerViewModel
    @State private var showAllModes = false
    @State private var draft = ScaleDraft()

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Resolution").font(.headline)
                Spacer()
                Button("All resolutions…") { showAllModes = true }
            }
            if let current = viewModel.currentMode {
                let mode =
                    draft.choice(in: viewModel.groupedModes)
                    .map { viewModel.groupedModes[$0].primaryMode } ?? current
                HStack(spacing: 8) {
                    Text(verbatim: "\(Int(mode.pointSize.width)) × \(Int(mode.pointSize.height))")
                        .font(.title2.weight(.semibold)).monospacedDigit()
                    FavoriteButton(viewModel: viewModel).disabled(draft.position != nil)
                    Spacer()
                    Text(
                        draft.position == nil
                            ? "\(mode.resolutionDescription) pixels" : "Release to preview"
                    )
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
            if viewModel.groupedModes.count > 1 {
                HStack(spacing: 12) {
                    scaleButton("Larger text", by: -1)
                    Slider(
                        value: Binding(
                            get: { draft.position ?? Double(viewModel.sliderIndex) },
                            set: { draft.update($0, in: viewModel.groupedModes) }),
                        in: 0...Double(viewModel.groupedModes.count - 1)
                    ) { editing in
                        if !editing, let index = draft.finish(in: viewModel.groupedModes) {
                            viewModel.sliderIndex = index
                        }
                    }
                    .accessibilityLabel("Workspace size")
                    .accessibilityValue(viewModel.currentMode?.quickLabel ?? "")
                    .accessibilityAdjustableAction { direction in
                        let next = viewModel.sliderIndex + (direction == .increment ? 1 : -1)
                        if viewModel.groupedModes.indices.contains(next) {
                            viewModel.sliderIndex = next
                        }
                    }
                    scaleButton("More space", by: 1)
                }
            }
            RefreshPicker(viewModel: viewModel)
            FavoriteStrip(viewModel: viewModel)
        }
        .onAppear { viewModel.loadIfNeeded() }
        .sheet(isPresented: $showAllModes) { ModePickerSheet(viewModel: viewModel) }
    }

    private func scaleButton(_ title: String, by step: Int) -> some View {
        let index = viewModel.sliderIndex + step
        return Button(title) { viewModel.sliderIndex = index }
            .font(.callout)
            .buttonStyle(.borderless)
            .disabled(!viewModel.groupedModes.indices.contains(index))
    }
}

struct FavoriteStrip: View {
    @ObservedObject var viewModel: ModePickerViewModel

    var body: some View {
        if !viewModel.favorites.isEmpty {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(viewModel.favorites) { mode in
                        Button {
                            viewModel.applyFavorite(mode)
                        } label: {
                            Label(
                                "\(mode.quickLabel) · \(mode.refreshLabel ?? "Auto")",
                                systemImage: viewModel.currentMode?.id == mode.id
                                    ? "checkmark" : "star"
                            ).font(.caption)
                        }
                    }
                }.padding(.vertical, 2)
            }
        }
    }
}

struct RefreshPicker: View {
    @ObservedObject var viewModel: ModePickerViewModel

    var body: some View {
        let choices = viewModel.refreshChoices
        if choices.count > 1, let current = viewModel.currentMode {
            HStack {
                Text("Refresh rate")
                Spacer()
                Picker(
                    "Refresh rate",
                    selection: Binding(
                        get: { current.refreshLabel ?? "Automatic" },
                        set: { label in
                            if let mode = choices.first(where: {
                                ($0.refreshLabel ?? "Automatic") == label
                            }) {
                                viewModel.applyFavorite(mode)
                            }
                        })
                ) {
                    ForEach(choices) { mode in
                        Text(mode.refreshLabel ?? "Automatic").tag(mode.refreshLabel ?? "Automatic")
                    }
                }
                .labelsHidden().fixedSize()
            }
        } else {
            HStack {
                Text("Refresh rate")
                Spacer()
                Text(viewModel.currentMode?.refreshLabel ?? "Automatic").foregroundStyle(.secondary)
            }
        }
    }
}

struct FavoriteButton: View {
    @ObservedObject var viewModel: ModePickerViewModel

    var body: some View {
        if let current = viewModel.currentMode {
            let active = viewModel.modeIsFavorite(current)
            let action = active ? "Remove from favorites" : "Add to favorites"
            Button {
                viewModel.toggleFavorite(mode: current)
            } label: {
                Image(systemName: active ? "star.fill" : "star").foregroundStyle(.orange)
            }
            .buttonStyle(.plain).help(action).accessibilityLabel(action)
        }
    }
}

extension DisplayMode {
    /// CoreGraphics often returns duplicate timings with different internal flags.
    /// Keep the active or starred variant when their visible details are identical.
    static func distinctChoices(
        _ modes: [DisplayMode], currentID: String?, favoriteIDs: Set<String>
    ) -> [DisplayMode] {
        func priority(_ mode: DisplayMode) -> Int {
            if mode.id == currentID { return 2 }
            return favoriteIDs.contains(mode.id) ? 1 : 0
        }
        var indices: [String: Int] = [:]
        var choices: [DisplayMode] = []
        for mode in modes {
            let key = "\(mode.quickLabel) \(mode.resolutionDescription) \(mode.refreshLabel ?? "")"
            if let index = indices[key] {
                if priority(mode) > priority(choices[index]) { choices[index] = mode }
            } else {
                indices[key] = choices.count
                choices.append(mode)
            }
        }
        return choices
    }
}

private struct ModePickerSheet: View {
    @ObservedObject var viewModel: ModePickerViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var hiDPIOnly = false

    private var filteredModes: [DisplayMode] {
        DisplayMode.distinctChoices(
            viewModel.allModes, currentID: viewModel.currentMode?.id,
            favoriteIDs: Set(viewModel.favorites.map(\.id))
        ).filter { (!hiDPIOnly || $0.isHiDPI) && $0.matchesSearch(search) }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("All resolutions").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                TextField("Search 2560x1440, 4K or 60 Hz", text: $search)
                    .textFieldStyle(.roundedBorder)
                Toggle("HiDPI only", isOn: $hiDPIOnly).toggleStyle(.checkbox)
            }
            List(filteredModes) { mode in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(
                            verbatim: "\(Int(mode.pointSize.width)) × \(Int(mode.pointSize.height))"
                        )
                        .font(.body.weight(.medium))
                        Text(
                            "\(mode.resolutionDescription) pixels · \(mode.refreshLabel ?? "Automatic refresh")\(mode.isHiDPI ? " · HiDPI" : "")"
                        )
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        viewModel.toggleFavorite(mode: mode)
                    } label: {
                        Image(systemName: viewModel.modeIsFavorite(mode) ? "star.fill" : "star")
                            .foregroundStyle(.orange)
                    }.buttonStyle(.borderless).accessibilityLabel("Toggle favorite")
                    Button(viewModel.currentMode?.id == mode.id ? "Current" : "Preview") {
                        viewModel.applyFavorite(mode)
                        dismiss()
                    }
                    .disabled(viewModel.currentMode?.id == mode.id)
                }.padding(.vertical, 4)
            }
            .overlay {
                if filteredModes.isEmpty { ContentUnavailableView.search(text: search) }
            }
            Text(
                "Only resolutions reported by macOS are shown. Changes revert after 15 seconds unless kept."
            )
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 570, height: 520)
    }
}
