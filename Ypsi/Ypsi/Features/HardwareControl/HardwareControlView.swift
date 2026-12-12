import SwiftUI

struct HardwareControlView: View {
    @ObservedObject var store: HardwareControlStore
    @State private var inputCode = ""
    @State private var pendingInput: DDCInputChange?

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Physical settings").font(.headline)
                    Spacer()
                    if store.isBusy { ProgressView().controlSize(.small) }
                    Button(store.hasProbed ? "Refresh" : "Check controls") {
                        Task { await store.refresh() }
                    }
                    .buttonStyle(.link).disabled(store.isBusy)
                    .accessibilityLabel(
                        store.hasProbed ? "Refresh monitor controls" : "Check controls")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(
                        "Dimming and warmth use software overlays. Changes here can stay on the monitor after you quit Ypsi. Switching inputs may hide this Mac’s picture."
                    )
                    .font(.callout).foregroundStyle(.secondary)
                    NoticeDisclosure.hardware
                }
                ForEach([DDCControl.brightness, .contrast, .volume]) { control in
                    if let reading = store.readings[control], reading.hasContinuousRange {
                        HardwareLevelRow(control: control, reading: reading) { value in
                            Task { await store.setFraction(value, for: control, expected: reading) }
                        }.disabled(store.isBusy)
                    }
                }
                if let input = store.readings[.input] {
                    inputSource(input)
                }
                if store.hasProbed && store.readings.isEmpty {
                    Text(store.failures[.brightness] ?? "No hardware controls reported.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if !store.hasProbed && !store.isBusy {
                    Text(
                        "Check which backlight, contrast, volume and input controls this monitor supports over DDC/CI."
                    )
                    .font(.callout).foregroundStyle(.secondary)
                }
                if !store.failures.isEmpty && !store.readings.isEmpty {
                    DisclosureGroup("Unavailable controls") {
                        ForEach(DDCControl.allCases.filter { store.failures[$0] != nil }) {
                            control in
                            Text("\(control.title): \(store.failures[control] ?? "")")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }.font(.callout)
                }
                if let message = store.message {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
            }.padding(8)
        }
        .alert(
            "Switch monitor input?",
            isPresented: Binding(
                get: { pendingInput != nil }, set: { if !$0 { pendingInput = nil } }),
            presenting: pendingInput
        ) { change in
            Button("Cancel", role: .cancel) {}
            Button("Switch input", role: .destructive) {
                inputCode = ""
                Task { await store.setInput(change) }
            }
        } message: { change in
            Text(
                "Switch from \(hex(change.from.current)) to \(hex(change.to))? This Mac’s picture may disappear. Use the monitor’s buttons to switch back. Ypsi won’t restore the input automatically."
            )
        }
        .onChange(of: ObjectIdentifier(store)) { _, _ in
            inputCode = ""
            pendingInput = nil
        }
    }

    private func hex(_ value: UInt16) -> String {
        String(format: "0x%04X", value)
    }

    private func inputSource(_ input: DDCReading) -> some View {
        DisclosureGroup("Input source · \(hex(input.current))") {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    "Use the code in your monitor’s manual. Switching inputs can disconnect this Mac."
                )
                .font(.callout).foregroundStyle(.secondary)
                HStack {
                    TextField("Input code, e.g. 0x1B", text: $inputCode)
                        .textFieldStyle(.roundedBorder)
                    Button("Switch…") { pendingInput = store.inputChange(for: inputCode) }
                        .disabled(store.inputChange(for: inputCode) == nil)
                }
                if !inputCode.isEmpty, !store.isBusy, store.inputChange(for: inputCode) == nil {
                    Text(
                        DDCPacket.inputValue(inputCode) == input.current
                            ? "This input is already selected."
                            : "Enter a code from 1 to 65535 in decimal or hexadecimal."
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.top, 6)
        }.font(.callout)
    }
}

private struct HardwareLevelRow: View {
    let control: DDCControl
    let reading: DDCReading
    let commit: (Double) -> Void
    @State private var draft: Double?
    @Environment(\.isEnabled) private var isEnabled

    private var label: (String, String) {
        switch control {
        case .brightness: ("Backlight", "sun.max.fill")
        case .contrast: ("Contrast", "circle.lefthalf.filled")
        case .volume: ("Volume", "speaker.wave.2.fill")
        case .input: ("Input", "cable.connector")
        }
    }

    var body: some View {
        let raw = draft.flatMap { try? reading.rawValue(for: $0) } ?? reading.current
        let fraction = Double(raw) / Double(reading.maximum)
        let percentage = fraction.formatted(
            .percent.precision(.fractionLength(0...(reading.maximum > 100 ? 1 : 0))))
        HStack(spacing: 8) {
            Image(systemName: label.1).foregroundStyle(.tint).frame(width: 20)
                .accessibilityHidden(true)
            Text(label.0).frame(width: 72, alignment: .leading)
            // A stepped SwiftUI slider draws a tick for every raw monitor unit. Keep the
            // track continuous and round the displayed value and final request identically.
            Slider(value: Binding(get: { draft ?? fraction }, set: { draft = $0 }), in: 0...1) {
                editing in
                guard !editing, let requested = draft else { return }
                // Return to readback immediately, even if the monitor ignores the request.
                draft = nil
                if isEnabled { commit(requested) }
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                adjust(increasing: press.key == .rightArrow || press.key == .upArrow)
                return .handled
            }
            .accessibilityLabel(control.title)
            .accessibilityValue("\(percentage), \(raw) of \(reading.maximum)")
            .accessibilityAdjustableAction { direction in
                adjust(increasing: direction == .increment)
            }
            Text(percentage).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 41, alignment: .trailing)
                .help("\(raw) of \(reading.maximum)")
                .accessibilityHidden(true)
        }
        .onChange(of: reading) { _, _ in draft = nil }
        .onChange(of: isEnabled) { _, enabled in if !enabled { draft = nil } }
    }

    private func adjust(increasing: Bool) {
        guard isEnabled, draft == nil, let next = reading.adjustedFraction(increasing: increasing)
        else { return }
        commit(next)
    }
}
