import Foundation

nonisolated struct SupportReport: Equatable, Sendable {
    nonisolated struct Environment: Equatable, Sendable {
        let appBuildLabel: String
        let osVersion: String
        let architecture: String

        static var currentArchitecture: String {
            #if arch(arm64)
                return "arm64"
            #elseif arch(x86_64)
                return "x86_64"
            #else
                return "unknown"
            #endif
        }

        @MainActor
        static var current: Self {
            Self(
                appBuildLabel: AppConfiguration.buildLabel(),
                osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                architecture: currentArchitecture
            )
        }
    }

    nonisolated enum DisplayKind: String, Equatable, Sendable {
        case builtIn = "Built-in"
        case external = "External"
        case virtual = "Virtual (Ypsi)"
    }

    nonisolated enum DisplayRole: Equatable, Sendable {
        case main
        case extended
        case mirrored(sourceIndex: Int?)
    }

    nonisolated enum HardwareControlReport: Equatable, Sendable {
        case notApplicableBuiltIn
        case notApplicableVirtual
        case unavailable
        case notChecked
        case probed([DDCControl: Bool])
    }

    nonisolated struct DisplayEntry: Equatable, Sendable {
        let index: Int
        let kind: DisplayKind
        let role: DisplayRole
        let pointWidth: Int
        let pointHeight: Int
        let pixelWidth: Int
        let pixelHeight: Int
        let uiScale: Double
        let refreshRate: Double?
        let availableModeCount: Int?
        let colorSpace: String
        let potentialHDRHeadroom: Double
        let hasStableIdentity: Bool
        let restoreOnConnect: Bool
        let appearance: DisplayAppearance
        let hardwareControls: HardwareControlReport
    }

    nonisolated struct Snapshot: Equatable, Sendable {
        let environment: Environment
        let savedSetupCount: Int
        let virtualDisplayActive: Bool
        let linkAppearance: Bool
        let brightnessShortcutsEnabled: Bool
        let previewShortcutsEnabled: Bool
        let hasPendingChange: Bool
        let hasInterruptedPreview: Bool
        let displays: [DisplayEntry]
    }

    private static let posix = Locale(identifier: "en_US_POSIX")
    private static let forbiddenScalars = CharacterSet.controlCharacters.union(.newlines)
    private static let controlOrder: [(control: DDCControl, label: String)] = [
        (.brightness, "backlight"),
        (.contrast, "contrast"),
        (.volume, "volume"),
        (.mute, "mute"),
        (.input, "input"),
    ]
    private static let standardColorSpaces: [String: String] = [
        "display p3": "Display P3",
        "p3": "P3",
        "dci-p3": "DCI-P3",
        "dci p3": "DCI-P3",
        "color lcd": "Color LCD",
        "srgb": "sRGB",
        "srgb iec61966-2.1": "sRGB IEC61966-2.1",
        "srgb iec61966-2-1": "sRGB IEC61966-2.1",
        "generic rgb": "Generic RGB Profile",
        "generic rgb profile": "Generic RGB Profile",
        "generic gray": "Generic Gray Profile",
        "generic gray profile": "Generic Gray Profile",
        "generic gray gamma 2.2 profile": "Generic Gray Gamma 2.2 Profile",
        "generic cmyk profile": "Generic CMYK Profile",
        "generic xyz profile": "Generic XYZ Profile",
        "generic lab profile": "Generic Lab Profile",
        "adobe rgb": "Adobe RGB (1998)",
        "adobe rgb (1998)": "Adobe RGB (1998)",
        "apple rgb": "Apple RGB",
        "rec. 709": "Rec. 709",
        "rec. 601": "Rec. 601",
        "rec. 2020": "Rec. 2020",
        "rec. 2100": "Rec. 2100",
        "rec. itu-r bt.709-5": "Rec. ITU-R BT.709-5",
        "rec. itu-r bt.2020-1": "Rec. ITU-R BT.2020-1",
        "itu-r bt.709": "ITU-R BT.709",
        "itu-r bt.2020": "ITU-R BT.2020",
        "bt.709": "BT.709",
        "bt.2020": "BT.2020",
        "bt.2100": "BT.2100",
        "aces": "ACES",
        "aces cg linear": "ACES CG Linear",
        "smpte": "SMPTE",
        "smpte rp 431-2-2007 dci (p3)": "SMPTE RP 431-2-2007 DCI (P3)",
        "hdtv": "HDTV",
        "sdtv": "SDTV",
        "ntsc": "NTSC",
        "pal": "PAL",
        "linear srgb": "Linear sRGB",
        "linear display p3": "Linear Display P3",
        "extended srgb": "Extended sRGB",
        "extended linear srgb": "Extended Linear sRGB",
        "extended linear display p3": "Extended Linear Display P3",
        "hd 709-a": "HD 709-A",
    ]

    let snapshot: Snapshot

    static func sanitizeColorSpace(_ name: String?) -> String {
        guard let name else { return "Not reported" }
        let cleaned = singleLine(name)
        guard !cleaned.isEmpty, cleaned.lowercased() != "not reported" else {
            return "Not reported"
        }
        // Exact allowlist matching prevents custom ICC suffixes from leaking serials or names.
        return standardColorSpaces[cleaned.lowercased()] ?? "Custom / monitor profile"
    }

    var formattedText: String {
        let env = snapshot.environment
        let setupLabel =
            snapshot.savedSetupCount == 1
            ? "1 saved setup" : "\(snapshot.savedSetupCount) saved setups"
        let workspaceParts = [
            setupLabel,
            "virtual display \(snapshot.virtualDisplayActive ? "active" : "inactive")",
            "link appearance \(snapshot.linkAppearance ? "on" : "off")",
            "brightness shortcuts \(snapshot.brightnessShortcutsEnabled ? "on" : "off")",
            "preview shortcuts \(snapshot.previewShortcutsEnabled ? "on" : "off")",
            "pending change \(Self.yesNo(snapshot.hasPendingChange))",
            "interrupted preview recovery \(Self.yesNo(snapshot.hasInterruptedPreview))",
        ]
        var lines = [
            "Ypsi Support Report",
            "Redacted: omits serial numbers, display IDs, display names, "
                + "setup names, and file paths.",
            "App: \(Self.singleLine(env.appBuildLabel))",
            "macOS: \(Self.singleLine(env.osVersion))",
            "Architecture: \(Self.singleLine(env.architecture))",
            "Workspace: \(workspaceParts.joined(separator: ", "))",
            "Displays: \(snapshot.displays.count) connected",
        ]
        for entry in snapshot.displays {
            lines.append("")
            let role = Self.roleText(entry.role)
            lines.append("Display \(entry.index) (\(entry.kind.rawValue), \(role))")
            lines.append(
                "  Resolution: \(entry.pointWidth) × \(entry.pointHeight) pt · "
                    + "\(entry.pixelWidth) × \(entry.pixelHeight) px · "
                    + Self.formatScale(entry.uiScale)
            )
            lines.append("  Refresh: \(Self.formatRefreshRate(entry.refreshRate))")
            let modeCount = entry.availableModeCount.map(String.init) ?? "unavailable"
            lines.append("  Available modes: \(modeCount)")
            lines.append("  Color space: \(Self.sanitizeColorSpace(entry.colorSpace))")
            lines.append("  HDR headroom: \(Self.formatHeadroom(entry.potentialHDRHeadroom))")
            lines.append(
                "  Identity: stable (\(Self.yesNo(entry.hasStableIdentity))), "
                    + "restore on connect: \(Self.yesNo(entry.restoreOnConnect))"
            )
            lines.append("  Software appearance: \(Self.formatAppearance(entry.appearance))")
            lines.append("  Monitor controls: \(Self.hardwareText(entry.hardwareControls))")
        }
        return lines.joined(separator: "\n")
    }

    private static func singleLine(_ text: String) -> String {
        let filtered = text.unicodeScalars.filter { !forbiddenScalars.contains($0) }
        return String(String.UnicodeScalarView(filtered))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func yesNo(_ flag: Bool) -> String { flag ? "yes" : "no" }

    private static func roleText(_ role: DisplayRole) -> String {
        switch role {
        case .main:
            return "main"
        case .extended:
            return "extended"
        case .mirrored(let sourceIndex):
            if let sourceIndex { return "mirrored from Display \(sourceIndex)" }
            return "mirrored"
        }
    }

    private static func formatScale(_ scale: Double) -> String {
        let safeScale = scale.isFinite && scale > 0 ? scale : 1
        return String(format: "%.1f×", locale: posix, safeScale)
    }

    private static func formatHeadroom(_ headroom: Double) -> String {
        let safeHeadroom = headroom.isFinite && headroom >= 0 ? headroom : 1
        return String(format: "%.1f×", locale: posix, safeHeadroom)
    }

    private static func formatRefreshRate(_ rate: Double?) -> String {
        guard let rate, rate.isFinite, rate > 0 else { return "Not reported" }
        let pattern = abs(rate - rate.rounded()) < 0.005 ? "%.0f Hz" : "%.2f Hz"
        return String(format: pattern, locale: posix, rate)
    }

    private static func formatAppearance(_ appearance: DisplayAppearance) -> String {
        let normalized = appearance.normalized
        let brightness = Int((normalized.brightness * 100).rounded())
        let warmth = Int((normalized.warmth * 100).rounded())
        return "\(brightness)% brightness, \(warmth)% warmth"
    }

    private static func hardwareText(_ report: HardwareControlReport) -> String {
        switch report {
        case .notApplicableBuiltIn:
            return "not applicable (built-in)"
        case .notApplicableVirtual:
            return "not applicable (virtual)"
        case .unavailable:
            return "unavailable"
        case .notChecked:
            return "not checked"
        case .probed(let map):
            let items = controlOrder.map { entry in
                "\(entry.label): \(map[entry.control] == true ? "available" : "unavailable")"
            }
            return "probed (\(items.joined(separator: ", ")))"
        }
    }
}
