import CoreGraphics
import Foundation

struct DisplayConfiguration {
    let displayID: CGDirectDisplayID
    var mode: DisplayMode
    var origin: CGPoint
    var mirrorSourceID: CGDirectDisplayID = kCGNullDirectDisplay
    var identity: String?

    func matches(_ screen: DisplayInfo, mode observed: DisplayMode?) -> Bool {
        guard let observed else { return false }
        return screen.id == displayID && observed.displayID == displayID
            && identity == screen.settingsKey
            && SavedDisplayMode(mode).matches(observed)
            && screen.mirrorSourceID == mirrorSourceID
            && (mirrorSourceID != kCGNullDirectDisplay || screen.bounds.origin == origin)
    }
}

@MainActor
protocol DisplayConfigurationApplying {
    func apply(_ configuration: [DisplayConfiguration]) throws
}

struct CoreGraphicsDisplayConfigurationService: DisplayConfigurationApplying {
    func apply(_ configuration: [DisplayConfiguration]) throws {
        try DisplayLayout.validate(configuration)
        guard
            configuration.allSatisfy({
                CGDisplayIsOnline($0.displayID) != 0 && $0.mode.rawMode != nil
                    && $0.identity == DisplayIdentity.key(for: $0.displayID)
            })
        else { throw WorkspaceError.invalidLayout }

        var transaction: CGDisplayConfigRef?
        try check(CGBeginDisplayConfiguration(&transaction))
        guard let transaction else { throw WorkspaceError.invalidLayout }
        var completed = false
        defer { if !completed { CGCancelDisplayConfiguration(transaction) } }

        // Clear old mirror relationships before configuring new modes and origins.
        for display in configuration {
            try check(
                CGConfigureDisplayMirrorOfDisplay(
                    transaction, display.displayID, kCGNullDirectDisplay))
        }
        for display in configuration {
            try check(
                CGConfigureDisplayWithDisplayMode(
                    transaction, display.displayID, display.mode.rawMode!, nil))
        }
        for display in configuration where display.mirrorSourceID == kCGNullDirectDisplay {
            try check(
                CGConfigureDisplayOrigin(
                    transaction, display.displayID,
                    Int32(display.origin.x.rounded()), Int32(display.origin.y.rounded())))
        }
        for display in configuration where display.mirrorSourceID != kCGNullDirectDisplay {
            try check(
                CGConfigureDisplayMirrorOfDisplay(
                    transaction, display.displayID, display.mirrorSourceID))
        }
        // Complete consumes the transaction, including on failure.
        completed = true
        try check(CGCompleteDisplayConfiguration(transaction, .forSession))
    }

    private func check(_ error: CGError) throws {
        guard error == .success else { throw WorkspaceError.configurationFailed(error) }
    }
}

enum DisplayPlacement: String, CaseIterable, Identifiable {
    case left = "Left"
    case right = "Right"
    case above = "Above"
    case below = "Below"
    var id: String { rawValue }
}

enum DisplayLayout {
    static func validate(_ configuration: [DisplayConfiguration]) throws {
        let ids = Set(configuration.map(\.displayID))
        guard !configuration.isEmpty, !ids.contains(kCGNullDirectDisplay),
            ids.count == configuration.count
        else {
            throw WorkspaceError.invalidLayout
        }
        var origins = Set<CGPoint>()
        for item in configuration {
            guard item.mode.displayID == item.displayID,
                item.origin.x.isFinite, item.origin.y.isFinite,
                item.origin.x.rounded() == item.origin.x,
                item.origin.y.rounded() == item.origin.y,
                abs(item.origin.x) <= 1_000_000, abs(item.origin.y) <= 1_000_000
            else { throw WorkspaceError.invalidLayout }
            if item.mirrorSourceID != kCGNullDirectDisplay {
                guard item.mirrorSourceID != item.displayID, ids.contains(item.mirrorSourceID),
                    configuration.first(where: { $0.displayID == item.mirrorSourceID })?
                        .mirrorSourceID == kCGNullDirectDisplay
                else { throw WorkspaceError.invalidLayout }
            } else if !origins.insert(item.origin).inserted {
                throw WorkspaceError.invalidLayout
            }
        }
        guard origins.contains(.zero) else { throw WorkspaceError.invalidLayout }
    }

    static func placing(
        _ id: CGDirectDisplayID, relativeTo referenceID: CGDirectDisplayID,
        at placement: DisplayPlacement, in configuration: [DisplayConfiguration]
    ) throws -> [DisplayConfiguration] {
        guard id != referenceID,
            let source = configuration.first(where: { $0.displayID == referenceID }),
            let index = configuration.firstIndex(where: { $0.displayID == id }),
            source.mirrorSourceID == kCGNullDirectDisplay,
            configuration[index].mirrorSourceID == kCGNullDirectDisplay
        else { throw WorkspaceError.invalidLayout }
        var result = configuration
        let size = result[index].mode.pointSize
        switch placement {
        case .left:
            result[index].origin = CGPoint(x: source.origin.x - size.width, y: source.origin.y)
        case .right:
            result[index].origin = CGPoint(
                x: source.origin.x + source.mode.pointSize.width, y: source.origin.y)
        case .above:
            result[index].origin = CGPoint(x: source.origin.x, y: source.origin.y - size.height)
        case .below:
            result[index].origin = CGPoint(
                x: source.origin.x, y: source.origin.y + source.mode.pointSize.height)
        }
        // Keep the same primary screen at (0, 0), including when it is the moved screen.
        if let mainID = configuration.first(where: { $0.origin == .zero && $0.mirrorSourceID == 0 }
        )?.displayID {
            result = try makingMain(mainID, in: result)
        }
        return result
    }

    /// Extending a mirror beside the main screen can collide with an existing desktop.
    /// Place it flush with the rightmost desktop, including when its source disconnected.
    static func extend(_ index: Int, in configuration: inout [DisplayConfiguration]) {
        let targetID = configuration[index].displayID
        let neighbor = configuration.filter { $0.displayID != targetID && $0.mirrorSourceID == 0 }
            .max { $0.origin.x + $0.mode.pointSize.width < $1.origin.x + $1.mode.pointSize.width }
        configuration[index].mirrorSourceID = kCGNullDirectDisplay
        configuration[index].origin =
            neighbor.map {
                CGPoint(x: $0.origin.x + $0.mode.pointSize.width, y: $0.origin.y)
            } ?? .zero
    }

    static func makingMain(_ id: CGDirectDisplayID, in configuration: [DisplayConfiguration]) throws
        -> [DisplayConfiguration]
    {
        guard let target = configuration.first(where: { $0.displayID == id }),
            target.mirrorSourceID == 0
        else {
            throw WorkspaceError.invalidLayout
        }
        return configuration.map {
            var item = $0
            item.origin.x -= target.origin.x
            item.origin.y -= target.origin.y
            return item
        }
    }
}
