import Foundation

/// The hardware and software platforms officially supported by Ypsi.
enum SupportedPlatform: String {
    /// Apple's desktop operating system.
    case macOS
}

/// A centralized store for application-wide configuration and platform constraints.
///
/// `AppConfiguration` provides build details and validates platform compatibility.
enum AppConfiguration {
    static let releaseHistoryURL = URL(
        string: "https://github.com/IamMikeHelsel/Ypsi-Display/releases")

    static func buildLabel(info: [String: Any] = Bundle.main.infoDictionary ?? [:]) -> String {
        func value(_ key: String) -> String? {
            guard let raw = info[key] as? String else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        switch (value("CFBundleShortVersionString"), value("CFBundleVersion")) {
        case (let version?, let build?): return "Ypsi \(version) (build \(build))"
        case (let version?, nil): return "Ypsi \(version)"
        case (nil, let build?): return "Ypsi build \(build)"
        case (nil, nil): return "Ypsi · Version unavailable"
        }
    }

    /// The primary platform targeted by this version of the application.
    static let supportedPlatform: SupportedPlatform = .macOS

    /// The minimum required macOS version (currently 26.0).
    static let minimumSupportedOS = OperatingSystemVersion(
        majorVersion: 26,
        minorVersion: 0,
        patchVersion: 0
    )

    /// Validates whether the specified operating system version meets the application's requirements.
    ///
    /// - Parameters:
    ///   - version: The `OperatingSystemVersion` to check.
    ///   - platform: The `SupportedPlatform` to check against. Defaults to the primary supported platform.
    /// - Returns: `true` if the version meets or exceeds the minimum requirements; otherwise, `false`.
    static func isSupported(
        _ version: OperatingSystemVersion,
        on platform: SupportedPlatform = supportedPlatform
    ) -> Bool {
        guard platform == .macOS else { return false }

        if version.majorVersion != minimumSupportedOS.majorVersion {
            return version.majorVersion > minimumSupportedOS.majorVersion
        }

        if version.minorVersion != minimumSupportedOS.minorVersion {
            return version.minorVersion >= minimumSupportedOS.minorVersion
        }

        return version.patchVersion >= minimumSupportedOS.patchVersion
    }
}
