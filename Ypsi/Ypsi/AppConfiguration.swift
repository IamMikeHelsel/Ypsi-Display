import Foundation

/// The hardware and software platforms officially supported by Ypsi.
enum SupportedPlatform: String {
    /// Apple's desktop operating system.
    case macOS
}

/// A centralized store for application-wide configuration and platform constraints.
///
/// `AppConfiguration` defines the minimum system requirements and provides
/// utility methods to validate platform compatibility.
enum AppConfiguration {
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
