import Foundation

/// One registered bundle on disk. Several copies can share a bundle identifier.
public struct PlugInCopy: Identifiable, Hashable, Sendable {
	/// The registry's UUID for this copy.
	public let id: String
	public let identifier: String
	public let version: String
	public let path: String
	public let name: String
	public let extensionPoint: ExtensionPoint
	public let election: Election
	/// The app that contains the plug-in.
	public let containerName: String?
	public let containerPath: String?
	public let registered: Date?
	/// The names of the effects an FxPlug bundle lists, without its on-screen controls.
	public let effects: [String]
	/// Whether this is the copy a host loads, as `pluginkit` resolves it.
	public let isActive: Bool
	/// Whether a host loads another copy instead, or cannot find this one at all.
	let isUnused: Bool
	public let location: Location

	/// Whether the copy is part of macOS.
	public var isSystem: Bool {
		path.hasPrefix("/System/") || (path.hasPrefix("/usr/") && !path.hasPrefix("/usr/local/"))
	}

	/// Whether removing the registration cannot change what a host loads, or the bundle is gone.
	public var isStale: Bool {
		switch location {
		case .missing, .trash: true
		case .temporary, .buildFolder: isUnused
		case .installed, .offline: false
		}
	}

	/// Whether the copy is stale, or a host loads it from a folder that macOS clears.
	public var needsAttention: Bool {
		isStale || location == .temporary
	}
}

/// Where a registered bundle lives, as far as it affects clean-up.
public enum Location: String, Hashable, Sendable {
	case installed
	/// An Xcode build products folder.
	case buildFolder
	/// A folder macOS clears on its own.
	case temporary
	case trash
	/// The bundle is no longer on disk.
	case missing
	/// The bundle is on a volume that is not mounted.
	case offline

	public var title: String {
		switch self {
		case .installed: "Installed"
		case .buildFolder: "Build folder"
		case .temporary: "Temporary folder"
		case .trash: "In the Trash"
		case .missing: "File missing"
		case .offline: "Disk not mounted"
		}
	}

	init(path: String, exists: (String) -> Bool) {
		if !exists(path) {
			self = Self.isOnUnmountedVolume(path, exists: exists) ? .offline : .missing
		} else if path.contains("/.Trash/") || path.contains("/.Trashes/") {
			self = .trash
		} else if path.contains("/DerivedData/") || path.contains("/Build/Products/") {
			self = .buildFolder
		} else if Self.temporaryRoots.contains(where: path.hasPrefix) {
			self = .temporary
		} else {
			self = .installed
		}
	}

	private static let temporaryRoots = [
		"/private/tmp/", "/tmp/", "/private/var/folders/", "/var/folders/", "/private/var/tmp/", "/var/tmp/",
	]

	private static func isOnUnmountedVolume(_ path: String, exists: (String) -> Bool) -> Bool {
		let parts = path.split(separator: "/", maxSplits: 2)
		guard parts.count > 1, parts[0] == "Volumes" else {
			return false
		}
		return !exists("/Volumes/\(parts[1])")
	}
}
