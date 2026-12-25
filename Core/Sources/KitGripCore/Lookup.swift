/// Finds the plug-in a person means by an identifier or a name.
public enum Lookup: Equatable {
	case found(PlugIn)
	case ambiguous([PlugIn])
	case none

	/// Tries the exact identifier, then the identifier and name ignoring case, then the containing app's name.
	public init(_ text: String, in plugIns: [PlugIn]) {
		if let exact = plugIns.first(where: { $0.identifier == text }) {
			self = .found(exact)
			return
		}
		let text = text.lowercased()
		var matches = plugIns.filter { $0.identifier.lowercased() == text || $0.name.lowercased() == text }
		if matches.isEmpty {
			matches = plugIns.filter { $0.copies.contains { $0.containerName?.lowercased() == text } }
		}
		switch matches.count {
		case 0: self = .none
		case 1: self = .found(matches[0])
		default: self = .ambiguous(matches)
		}
	}
}
