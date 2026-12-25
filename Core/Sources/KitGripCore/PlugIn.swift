import Foundation

/// A plug-in as a host sees it: one bundle identifier and every registered copy of it.
public struct PlugIn: Identifiable, Hashable, Sendable {
	/// The active copy first, then the newest registrations.
	public let copies: [PlugInCopy]

	public var id: String { primary.identifier }
	public var identifier: String { primary.identifier }
	public var name: String { primary.name }
	public var election: Election { primary.election }
	public var extensionPoint: ExtensionPoint { primary.extensionPoint }

	/// The copy a host loads.
	public var primary: PlugInCopy { copies[0] }
	public var isSystem: Bool { copies.allSatisfy(\.isSystem) }
	/// Whether Apple makes the plug-in. Final Cut Pro and Motion ship plug-ins of their own that they rely on.
	public var isApple: Bool { identifier.hasPrefix("com.apple.") }
	public var needsAttention: Bool { copies.contains(where: \.needsAttention) }
	public var staleCopies: [PlugInCopy] { copies.filter(\.isStale) }

	init?(copies: [PlugInCopy]) {
		guard !copies.isEmpty else {
			return nil
		}
		self.copies = copies.sorted { left, right in
			if left.isActive != right.isActive {
				return left.isActive
			}
			return (left.registered ?? .distantPast, left.path) > (right.registered ?? .distantPast, right.path)
		}
	}

	/// Groups copies by bundle identifier, sorted by name.
	public static func grouping(_ copies: [PlugInCopy]) -> [PlugIn] {
		Dictionary(grouping: copies, by: \.identifier)
			.values
			.compactMap(PlugIn.init)
			.sorted { ($0.name.lowercased(), $0.identifier) < ($1.name.lowercased(), $1.identifier) }
	}

	/// Whether the copy can be unregistered without taking away a plug-in the user elected to use
	/// or one that Apple supplies.
	public func canUnregister(_ copy: PlugInCopy) -> Bool {
		if copy.isSystem {
			return false
		}
		return copy.isStale || !(copy.isActive && (election == .use || isApple))
	}

	public func matches(_ search: String) -> Bool {
		let search = search.trimmingCharacters(in: .whitespaces)
		if search.isEmpty {
			return true
		}
		let fields = copies.flatMap { [$0.name, $0.identifier, $0.containerName ?? "", $0.path] + $0.effects }
		return fields.contains { $0.localizedCaseInsensitiveContains(search) }
	}
}
