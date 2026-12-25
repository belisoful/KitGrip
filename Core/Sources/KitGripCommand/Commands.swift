import Foundation
import KitGripCore

struct CommandError: LocalizedError {
	let errorDescription: String?

	init(_ message: String) {
		errorDescription = message
	}
}

struct Commands {
	let registry = Registry()

	func list(_ arguments: inout Arguments) throws {
		let system = arguments.flag("--system")
		let all = arguments.flag("--all")
		let attention = arguments.flag("--attention")
		let json = arguments.flag("--json")
		let point = try arguments.option("--point")
		let search = try arguments.rest().joined(separator: " ")

		let plugIns = try registry.plugIns().filter { plugIn in
			if let point {
				let names = [plugIn.extensionPoint.identifier, plugIn.extensionPoint.title]
				guard names.contains(where: { $0.caseInsensitiveCompare(point) == .orderedSame }) else {
					return false
				}
			} else if !system {
				guard !plugIn.isSystem, all || plugIn.extensionPoint.isProVideo else {
					return false
				}
			}
			return (!attention || plugIn.needsAttention) && plugIn.matches(search)
		}
		if json {
			return try printJSON(plugIns)
		}
		guard !plugIns.isEmpty else {
			return print("No matching plug-ins.")
		}
		let showsPoint = Set(plugIns.map(\.extensionPoint)).count > 1
		var rows = [["LOADS", "NAME", "VERSION"] + (showsPoint ? ["KIND"] : []) + ["IDENTIFIER", "NOTES"]]
		rows += plugIns.map { plugIn in
			[plugIn.election.title, plugIn.name, plugIn.primary.version]
				+ (showsPoint ? [plugIn.extensionPoint.title] : [])
				+ [plugIn.identifier, notes(plugIn)]
		}
		printTable(rows)
	}

	func info(_ arguments: inout Arguments) throws {
		for name in try arguments.rest(orUsage: "info PLUGIN") {
			let plugIn = try find(name, in: registry.plugIns())
			print("\(plugIn.name)  (\(plugIn.identifier))".shown())
			print("  Kind     \(plugIn.extensionPoint.title)".shown())
			print("  Loads    \(plugIn.election.title)")
			if !plugIn.primary.effects.isEmpty {
				print("  Effects  \(plugIn.primary.effects.joined(separator: ", "))".shown())
			}
			for copy in plugIn.copies {
				var facts = ["version \(copy.version)", copy.location.title.lowercased()]
				if let registered = copy.registered {
					facts.append("registered \(registered.formatted(date: .abbreviated, time: .shortened))")
				}
				if copy.isStale {
					facts.append("stale")
				}
				print("\(copy.isActive ? "→" : " ") \(copy.path)".shown())
				print("    \(facts.joined(separator: ", "))".shown())
			}
		}
	}

	func points(_ arguments: inout Arguments) throws {
		try arguments.finish()
		let groups = Dictionary(grouping: try registry.plugIns(), by: \.extensionPoint)
		printTable([["COUNT", "KIND", "IDENTIFIER"]] + groups.keys.sorted().map { point in
			["\(groups[point]?.count ?? 0)", point.title, point.identifier]
		})
	}

	func elect(_ election: Election, _ arguments: inout Arguments) throws {
		let force = arguments.flag("--force")
		let names = try arguments.rest(orUsage: "enable|disable|reset PLUGIN...")
		let known = try registry.plugIns()
		// Every name resolves before anything changes.
		let plugIns = try names.map { try find($0, in: known) }
		if election == .ignore, !force, let apple = plugIns.first(where: \.isApple) {
			throw CommandError("\(apple.identifier) is Apple's, and its host may rely on it. Add --force to disable it.")
		}
		for plugIn in plugIns {
			try registry.elect(election, identifier: plugIn.identifier)
			print("\(plugIn.name): \(election.title)".shown())
		}
	}

	func validate(_ arguments: inout Arguments) throws {
		var candidates: [Candidate] = []
		var unreadable = 0
		for path in try arguments.rest(orUsage: "validate PATH...") {
			do {
				candidates += try registry.validate(path)
			} catch let error as KitGripError {
				unreadable += 1
				print("✗ \(error.localizedDescription)".shown(keepingLines: true))
			}
		}
		for candidate in candidates {
			print("\(candidate.isValid ? "✓" : "✗") \(candidate.name)  \(candidate.path)".shown())
			for issue in candidate.issues {
				print("    \(issue.severity == .error ? "error" : "warning"): \(issue.message)".shown())
			}
		}
		let invalid = candidates.filter { !$0.isValid }.count + unreadable
		if invalid > 0 {
			throw CommandError("\(invalid) of \(candidates.count + unreadable) cannot be registered.")
		}
	}

	func register(_ arguments: inout Arguments) throws {
		let paths = try arguments.rest(orUsage: "register PATH...")
		// Every path is checked before anything changes.
		for candidate in try paths.flatMap(registry.validate) {
			let problems = candidate.issues.filter { $0.severity == .error }.map(\.message)
			guard problems.isEmpty else {
				throw KitGripError.invalid(path: candidate.path, problems: problems)
			}
			for issue in candidate.issues {
				print("Warning: \(candidate.name): \(issue.message)".shown())
			}
		}
		for path in paths {
			for bundle in try registry.register(path) {
				print("Registered \(bundle)".shown())
			}
		}
	}

	func unregister(_ arguments: inout Arguments) throws {
		let force = arguments.flag("--force")
		let paths = try arguments.rest(orUsage: "unregister PATH...")
		let known = try registry.plugIns()
		// An app and a plug-in inside it can both be named, so each copy counts once.
		var seen: Set<PlugInCopy.ID> = []
		let targets = try paths.flatMap { try registeredCopies(at: $0, in: known) }.filter { seen.insert($0.1.id).inserted }
		for (plugIn, copy) in targets where !plugIn.canUnregister(copy) {
			guard !copy.isSystem else {
				throw CommandError("\(copy.path) is part of macOS.")
			}
			guard force else {
				throw CommandError(
					"\(copy.path) is the copy of \(plugIn.name) in use. "
						+ (plugIn.isApple ? "An Apple app may rely on it. Add --force to go ahead." : "Disable it first, or add --force.")
				)
			}
		}
		for (_, copy) in targets {
			try registry.unregister(copy.path)
			print("Unregistered \(copy.path)".shown())
		}
	}

	func clean(_ arguments: inout Arguments) throws {
		let confirmed = arguments.flag("--yes")
		try arguments.finish()
		let stale = try registry.plugIns().flatMap(\.staleCopies).filter { !$0.isSystem }
		guard !stale.isEmpty else {
			return print("Nothing to clean.")
		}
		guard confirmed else {
			printTable([["REASON", "PATH"]] + stale.map { [$0.location.title, $0.path] })
			return print("\nNothing changed. Run `kitgrip clean --yes` to unregister \(stale.count). No files are deleted.")
		}
		var failures = 0
		for copy in stale {
			do {
				try registry.unregister(copy.path)
				print("Unregistered \(copy.path)".shown())
			} catch {
				failures += 1
				print("Kept \(copy.path): \(error.localizedDescription)".shown())
			}
		}
		if failures > 0 {
			throw CommandError("\(failures) of \(stale.count) could not be unregistered.")
		}
	}

	private func find(_ name: String, in plugIns: [PlugIn]) throws -> PlugIn {
		switch Lookup(name, in: plugIns) {
		case .found(let plugIn):
			return plugIn
		case .ambiguous(let matches):
			let choices = matches.map { "  \($0.identifier)" }.joined(separator: "\n")
			throw CommandError("\(name) matches more than one plug-in. Use an identifier:\n\(choices)")
		case .none:
			throw CommandError("No plug-in named \(name). `kitgrip list --system` shows them all.")
		}
	}

	/// The registered copies at a plug-in's path, or inside an app's path.
	private func registeredCopies(at path: String, in plugIns: [PlugIn]) throws -> [(PlugIn, PlugInCopy)] {
		let paths = Registry.spellings(of: path)
		let found = plugIns.flatMap { plugIn in
			plugIn.copies
				.filter { paths.contains($0.path) || $0.containerPath.map(paths.contains) == true }
				.map { (plugIn, $0) }
		}
		guard !found.isEmpty else {
			throw CommandError("Nothing is registered at \(path).")
		}
		return found
	}

	private func notes(_ plugIn: PlugIn) -> String {
		var notes: [String] = []
		if plugIn.primary.location != .installed {
			notes.append(plugIn.primary.location.title.lowercased())
		}
		if plugIn.copies.count > 1 {
			notes.append("\(plugIn.copies.count) copies")
		}
		if !plugIn.staleCopies.isEmpty {
			notes.append("\(plugIn.staleCopies.count) stale")
		}
		return notes.joined(separator: ", ")
	}

	private func printTable(_ rows: [[String]]) {
		table(rows).forEach { print($0) }
	}

	func table(_ rows: [[String]]) -> [String] {
		let rows = rows.map { $0.map { $0.shown() } }
		let widths = rows[0].indices.map { column in rows.map { $0[column].count }.max() ?? 0 }
		return rows.map { row in
			let cells = zip(row, widths).map { $0 + String(repeating: " ", count: $1 - $0.count) }
			return cells.joined(separator: "  ").replacing(/\s+$/, with: "")
		}
	}

	private func printJSON(_ plugIns: [PlugIn]) throws {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
		encoder.dateEncodingStrategy = .iso8601
		print(String(decoding: try encoder.encode(plugIns.map(PlugInRecord.init)), as: UTF8.self))
	}
}

/// The `--json` shape of a plug-in.
struct PlugInRecord: Encodable {
	struct Copy: Encodable {
		let path: String
		let version: String
		let app: String?
		let registered: Date?
		let active: Bool
		let stale: Bool
		let location: String
	}

	let identifier: String
	let name: String
	let extensionPoint: String
	let election: String
	let effects: [String]
	let copies: [Copy]

	init(_ plugIn: PlugIn) {
		identifier = plugIn.identifier
		name = plugIn.name
		extensionPoint = plugIn.extensionPoint.identifier
		election = plugIn.election.title.lowercased()
		effects = plugIn.primary.effects
		copies = plugIn.copies.map {
			Copy(
				path: $0.path,
				version: $0.version,
				app: $0.containerPath,
				registered: $0.registered,
				active: $0.isActive,
				stale: $0.isStale,
				location: $0.location.rawValue
			)
		}
	}
}
