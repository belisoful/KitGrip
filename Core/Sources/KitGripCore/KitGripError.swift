import Foundation

public enum KitGripError: LocalizedError, Equatable {
	case toolFailed(String)
	case unreadableRegistry
	case noSuchFile(String)
	case noPlugIns(String)
	case invalid(path: String, problems: [String])
	case notRegistered(paths: [String], reason: String?, registered: [String])
	case stillRegistered(String)
	case electionNotApplied(String)

	public var errorDescription: String? {
		switch self {
		case .toolFailed(let message):
			"pluginkit failed: \(message)"
		case .unreadableRegistry:
			"The plug-in registry is in a format KitGrip cannot read."
		case .noSuchFile(let path):
			"There is no file at \(path)."
		case .noPlugIns(let path):
			"\(path) contains no plug-ins. KitGrip accepts an app, an .appex, or a .pluginkit bundle."
		case .invalid(let path, let problems):
			"\(path) is not a usable plug-in.\n" + problems.map { "  • \($0)" }.joined(separator: "\n")
		case .notRegistered(let paths, let reason, let registered):
			"macOS did not register \(paths.joined(separator: " or ")). "
				+ (reason ?? "Check that it is signed and inside an app.")
				+ (registered.isEmpty ? "" : "\nIt did register \(registered.joined(separator: " and ")).")
		case .stillRegistered(let path):
			"macOS kept or re-added \(path). It rediscovers plug-ins that are still on disk, and it cannot remove one "
				+ "whose path has an accented letter. Ignore the plug-in or delete its app."
		case .electionNotApplied(let identifier):
			"macOS did not change the setting for \(identifier)."
		}
	}
}
