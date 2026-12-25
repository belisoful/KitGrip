import Foundation

/// Reads the reply `pluginkit --raw -m` prints: a transport header, then a property list array.
struct RegistryParser {
	var exists: (String) -> Bool = FileProbe.exists

	func entries(in output: Data) throws -> [[String: Any]] {
		// The array opens on a line of its own. The header above it is debug text, not a property list.
		guard let start = output.range(of: Data("\n(\n".utf8)) else {
			throw KitGripError.unreadableRegistry
		}
		let array = Data(output[start.lowerBound...])
		guard let entries = Self.propertyList(array) ?? Self.propertyList(Self.replacingBinaryValues(in: array)) else {
			throw KitGripError.unreadableRegistry
		}
		return entries
	}

	private static func propertyList(_ data: Data) -> [[String: Any]]? {
		(try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [[String: Any]]
	}

	/// Replaces binary Info.plist values, printed as `{length = 3, bytes = 0x616263}`, with empty strings.
	///
	/// That form is not a property list, so one such value makes the whole reply unreadable.
	private static func replacingBinaryValues(in data: Data) -> Data {
		// The first alternative steps over quoted strings, which can contain the same text.
		let pattern = #""((?:[^"\\]|\\[\s\S])*+)"|\{length = \d+, bytes = 0x[0-9a-f .]*\}"#
		guard let expression = try? NSRegularExpression(pattern: pattern) else {
			return data
		}
		let text = String(decoding: data, as: UTF8.self)
		let range = NSRange(text.startIndex..., in: text)
		return Data(expression.stringByReplacingMatches(in: text, range: range, withTemplate: "\"$1\"").utf8)
	}

	/// - Parameters:
	///   - all: Every copy of the plug-ins that hosts can find.
	///   - active: The copies a host loads.
	///   - unfiltered: The reply to a query without a platform, which alone lists some left-over entries.
	func copies(all: Data, active: Data, unfiltered: Data) throws -> [PlugInCopy] {
		// The registry can give a copy a new UUID between two queries. Its path stays the same.
		let active = Set(try entries(in: active).compactMap(Self.path))
		let found = try entries(in: all)
		let findable = Set(found.compactMap(Self.path))
		let used = Set(found.filter { Self.path($0).map(active.contains) == true }.compactMap { $0["identifier"] as? String })
		let leftOver = try entries(in: unfiltered).filter { Self.path($0).map(findable.contains) == false }
		return found.compactMap { entry in
			let isActive = Self.path(entry).map(active.contains) == true
			let hasActiveCopy = (entry["identifier"] as? String).map(used.contains) == true
			return copy(from: entry, isActive: isActive, isUnused: !isActive && hasActiveCopy)
		} + leftOver.compactMap { copy(from: $0, isActive: false, isUnused: true) }
	}

	private static func path(_ entry: [String: Any]) -> String? {
		entry["path"] as? String
	}

	private func copy(from entry: [String: Any], isActive: Bool, isUnused: Bool) -> PlugInCopy? {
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
			isActive: isActive,
			isUnused: isUnused,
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
	///
	/// When the file is gone, the folders that remain are resolved.
	static func canonical(_ path: String) -> String {
		let absolute = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).path
		if let resolved = realpath(absolute, nil) {
			defer { free(resolved) }
			// The registry leaves out the prefix of the data volume.
			let path = String(cString: resolved)
			let volume = "/System/Volumes/Data"
			return path.hasPrefix(volume + "/") ? String(path.dropFirst(volume.count)) : path
		}
		let parent = (absolute as NSString).deletingLastPathComponent
		guard parent != absolute else {
			return absolute
		}
		return (canonical(parent) as NSString).appendingPathComponent((absolute as NSString).lastPathComponent)
	}
}
