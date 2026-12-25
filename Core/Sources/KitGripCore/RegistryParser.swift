import Foundation

/// Reads the reply `pluginkit --raw -m` prints: a transport header, then a property list array.
struct RegistryParser {
	var exists: (String) -> Bool = FileProbe.exists

	func entries(in output: Data) throws -> [[String: Any]] {
		// The array opens on a line of its own. The header above it is debug text, not a property list.
		guard let start = output.range(of: Data("\n(\n".utf8)) else {
			throw KitGripError.unreadableRegistry
		}
		let array = output[start.lowerBound...]
		guard
			let list = try? PropertyListSerialization.propertyList(from: Data(array), format: nil),
			let entries = list as? [[String: Any]]
		else {
			throw KitGripError.unreadableRegistry
		}
		return entries
	}

	func copies(all: Data, active: Data) throws -> [PlugInCopy] {
		let activeIDs = Set(try entries(in: active).compactMap { $0["uuid"] as? String })
		return try entries(in: all).compactMap { copy(from: $0, activeIDs: activeIDs) }
	}

	private func copy(from entry: [String: Any], activeIDs: Set<String>) -> PlugInCopy? {
		guard
			let id = entry["uuid"] as? String,
			let identifier = entry["identifier"] as? String,
			let path = entry["path"] as? String
		else {
			return nil
		}
		let info = entry["bundleInfo"] as? [String: Any] ?? [:]
		let annotations = entry["annotations"] as? [String: Any] ?? [:]
		let fileName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
		let point = ExtensionPoint(info: info)
		return PlugInCopy(
			id: id,
			identifier: identifier,
			version: entry["version"] as? String ?? "",
			path: path,
			name: PlugInName.make(fileName: fileName, info: info, point: point),
			extensionPoint: point ?? ExtensionPoint("Unknown"),
			election: Election(registryValue: number(annotations["election"]) ?? 0),
			containerName: text(entry["localizedContainingDisplayName"]),
			containerPath: text(entry["containingPath"]),
			registered: number(entry["lastmodified"]).map { Date(timeIntervalSince1970: TimeInterval($0)) },
			effects: effects(info),
			isActive: activeIDs.contains(id),
			location: Location(path: path, exists: exists)
		)
	}

	private func effects(_ info: [String: Any]) -> [String] {
		let list = info["ProPlugPlugInList"] as? [[String: Any]] ?? []
		return list.compactMap { effect in
			let protocols = effect["protocolNames"] as? [String] ?? []
			if protocols.contains("FxOnScreenControl") {
				return nil
			}
			// Apple's template names an effect with a localization key, "Name::FxPlug Name".
			return text(effect["displayName"])?.components(separatedBy: "::FxPlug Name").first
		}
	}

	private func text(_ value: Any?) -> String? {
		guard let value = value as? String, !value.isEmpty else {
			return nil
		}
		return value
	}

	/// The old-style property list format has no number type, so numbers arrive as strings.
	private func number(_ value: Any?) -> Int? {
		(value as? String).flatMap(Int.init) ?? value as? Int
	}
}

enum FileProbe {
	/// Whether something is at the path. A path the process may not inspect counts as present.
	static func exists(_ path: String) -> Bool {
		var info = stat()
		return lstat(path, &info) == 0 || (errno != ENOENT && errno != ENOTDIR)
	}

	/// The absolute path with symbolic links resolved, in the `/private/tmp` form the registry stores.
	static func canonical(_ path: String) -> String {
		let absolute = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).path
		guard let resolved = realpath(absolute, nil) else {
			return absolute
		}
		defer { free(resolved) }
		return String(cString: resolved)
	}
}
