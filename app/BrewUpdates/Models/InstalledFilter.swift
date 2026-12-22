import Foundation

/// The kind and status filters of the Installed screen. Pure logic, so it is tested without UI.
enum InstalledKindFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case formulae = "Formulae"
    case casks = "Casks"

    var id: String { rawValue }

    func matches(_ package: InstalledPackage) -> Bool {
        switch self {
        case .all: true
        case .formulae: package.kind == .formula
        case .casks: package.kind == .cask
        }
    }
}

/// One chip of the status bar above the table
enum InstalledStatusFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case outdated = "Outdated"
    /// Self-updating apps that haven't caught up; brew doesn't count these as outdated
    case updatePending = "Update pending"
    case requested = "Requested"
    case dependencies = "Dependencies"
    case pinned = "Pinned"
    case deprecated = "Deprecated"
    case appMissing = "App missing"

    var id: String { rawValue }

    /// Chips that only matter when something is in them are hidden at zero (the rest always show)
    var alwaysShown: Bool {
        switch self {
        case .all, .outdated, .requested, .dependencies: true
        case .updatePending, .pinned, .deprecated, .appMissing: false
        }
    }

    func matches(_ package: InstalledPackage) -> Bool {
        switch self {
        case .all: true
        case .outdated: package.isOutdated
        case .updatePending: package.isSelfUpdateBehind
        case .requested: package.installedOnRequest
        case .dependencies: !package.installedOnRequest
        case .pinned: package.isPinned
        case .deprecated: package.deprecation != nil
        case .appMissing: package.isAppMissing
        }
    }

    /// How many packages each chip would show, for packages that already pass the kind filter
    static func counts(in packages: [InstalledPackage]) -> [InstalledStatusFilter: Int] {
        var result: [InstalledStatusFilter: Int] = [:]
        for filter in allCases {
            result[filter] = packages.count(where: filter.matches)
        }
        return result
    }
}
