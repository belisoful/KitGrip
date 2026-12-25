/// The per-user choice that decides whether a host loads a plug-in.
///
/// An election belongs to a bundle identifier, so every copy of a plug-in shares it.
public enum Election: Hashable, Sendable {
	/// No explicit choice. macOS decides.
	case automatic
	/// The user chose to load the plug-in.
	case use
	/// The user chose to skip the plug-in.
	case ignore
	/// A registry value with no documented meaning, such as the debugger election.
	case other(Int)

	/// The choices `pluginkit -e` accepts.
	public static let settable: [Election] = [.automatic, .use, .ignore]

	init(registryValue: Int) {
		switch registryValue {
		case 0: self = .automatic
		case 1: self = .use
		case 2: self = .ignore
		default: self = .other(registryValue)
		}
	}

	/// The word `pluginkit -e` takes, or nil for a value it cannot set.
	var argument: String? {
		switch self {
		case .automatic: "default"
		case .use: "use"
		case .ignore: "ignore"
		case .other: nil
		}
	}

	public var title: String {
		switch self {
		case .automatic: "Default"
		case .use: "Use"
		case .ignore: "Ignore"
		case .other(let value): "Other (\(value))"
		}
	}
}
