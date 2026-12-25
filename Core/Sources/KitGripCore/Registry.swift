import CoreServices
import Foundation

/// The current user's plug-in registry, read and changed through `pluginkit(8)`.
///
/// `pluginkit` exits with status 0 when it matches nothing or macOS rejects a bundle, so every
/// change here reads the registry back and throws if the change did not take effect.
/// The calls block; an app makes them away from the main actor.
public struct Registry: Sendable {
	private static let tool = "/usr/bin/pluginkit"
	/// Without explicit platforms, a match with `-A` or `-D` leaves out every FxPlug plug-in.
	private static let platforms = ["-P", "native", "-P", "maccatalyst"]

	private let runner: any ToolRunning
	private let attempts: Int
	private let interval: TimeInterval
	private let registerApp: @Sendable (URL) -> Void
	private let check: @Sendable (String) -> Candidate

	public init() {
		self.init(runner: ProcessRunner(), attempts: 12, interval: 0.25) { app in
			_ = LSRegisterURL(app as CFURL, true)
		}
	}

	init(
		runner: any ToolRunning,
		attempts: Int,
		interval: TimeInterval,
		check: @escaping @Sendable (String) -> Candidate = { Candidate(path: $0) },
		registerApp: @escaping @Sendable (URL) -> Void
	) {
		self.runner = runner
		self.attempts = attempts
		self.interval = interval
		self.check = check
		self.registerApp = registerApp
	}

	/// Every registered plug-in, macOS components included.
	public func plugIns() throws -> [PlugIn] {
		PlugIn.grouping(try copies(matching: []))
	}

	/// Sets whether hosts load a plug-in. The election applies to all of its copies.
	public func elect(_ election: Election, identifier: String) throws {
		guard let argument = election.argument else {
			throw KitGripError.electionNotApplied(identifier)
		}
		_ = try pluginkit(["-e", argument] + Self.platforms + ["-i", identifier])
		let applied = try settles {
			let copies = try copies(matching: ["-i", identifier])
			return !copies.isEmpty && copies.allSatisfy { $0.election == election }
		}
		guard applied else {
			throw KitGripError.electionNotApplied(identifier)
		}
	}

	/// Checks an app's plug-ins, or a single plug-in bundle, without registering anything.
	public func validate(_ path: String) throws -> [Candidate] {
		let known = try plugIns()
		return try PlugInFinder.plugIns(at: path).map { bundle in
			var candidate = check(bundle)
			if let point = candidate.extensionPoint, !point.isKnown, !known.contains(where: { $0.extensionPoint == point }) {
				candidate.issues.append(.warning("No other plug-in on this Mac is of its kind, \(point.identifier). Check the spelling."))
			}
			let others = known.first { $0.identifier == candidate.identifier }?.copies.filter { $0.path != bundle } ?? []
			if let other = others.first {
				let more = others.count > 1 ? " and \(others.count - 1) more" : ""
				candidate.issues.append(.warning("Another copy is already registered: \(other.path)\(more)."))
			}
			return candidate
		}
	}

	/// Validates and registers an app's plug-ins, or a single plug-in bundle.
	///
	/// Nothing is registered when any of the plug-ins is invalid. When macOS refuses a valid one, the others stay
	/// registered and the error names them.
	/// - Returns: The registered plug-in paths.
	@discardableResult
	public func register(_ path: String) throws -> [String] {
		let bundles = try PlugInFinder.plugIns(at: path)
		for candidate in bundles.map(check) where !candidate.isValid {
			let problems = candidate.issues.filter { $0.severity == .error }.map(\.message)
			throw KitGripError.invalid(path: candidate.path, problems: problems)
		}
		// macOS rejects a plug-in whose containing app Launch Services has not seen.
		for app in Set(bundles.compactMap(PlugInFinder.containingApp)) {
			registerApp(app)
		}
		for bundle in bundles {
			_ = try pluginkit(["-a", bundle])
		}
		let refused = try bundles.filter { bundle in try !settles { try isRegistered(bundle) } }
		if let first = refused.first {
			throw KitGripError.notRegistered(
				paths: refused,
				reason: rejectionReason(for: first),
				registered: bundles.filter { !refused.contains($0) }
			)
		}
		return bundles
	}

	/// Removes the registration of one bundle. The bundle stays on disk.
	///
	/// The path can name a bundle that is already deleted.
	public func unregister(_ path: String) throws {
		// `pluginkit` can fail for a registered path, such as one with an accented letter. The registry has the answer.
		_ = try? pluginkit(["-r", path])
		guard try settles({ try !isRegistered(path) && !isLeftOver(path) }) else {
			throw KitGripError.stillRegistered(path)
		}
	}

	/// The forms a path can take in the registry: as given, and with symbolic links resolved.
	public static func spellings(of path: String) -> Set<String> {
		[URL(fileURLWithPath: (path as NSString).expandingTildeInPath).path, FileProbe.canonical(path)]
	}

	private func copies(matching filter: [String]) throws -> [PlugInCopy] {
		// A copy that appears between the queries must not look left over, so the query for all of them comes last.
		let unfiltered = try pluginkit(["--raw", "-m"] + filter)
		let query = ["--raw", "-m"] + Self.platforms + filter
		let active = try pluginkit(query)
		return try RegistryParser().copies(all: pluginkit(query + ["-A", "-D"]), active: active, unfiltered: unfiltered)
	}

	private func isRegistered(_ path: String) throws -> Bool {
		let all = try pluginkit(["--raw", "-m"] + Self.platforms + ["-A", "-D"])
		let paths = [path, FileProbe.canonical(path)]
		return try RegistryParser().entries(in: all).contains { ($0["path"] as? String).map(paths.contains) == true }
	}

	/// Whether the path remains in the unfiltered list, where hosts do not look.
	private func isLeftOver(_ path: String) throws -> Bool {
		try RegistryParser().entries(in: pluginkit(["--raw", "-m"])).contains { $0["path"] as? String == path }
	}

	private func pluginkit(_ arguments: [String]) throws -> Data {
		try runner.run(Self.tool, arguments)
	}

	/// Polls until the condition holds, because the registry daemon applies changes asynchronously.
	private func settles(_ condition: () throws -> Bool) throws -> Bool {
		for attempt in 0..<attempts {
			if attempt > 0 {
				Thread.sleep(forTimeInterval: interval)
			}
			if try condition() {
				return true
			}
		}
		return false
	}

	/// The registry daemon explains a rejection only in the system log.
	private func rejectionReason(for path: String) -> String? {
		let predicate = "subsystem == \"com.apple.PlugInKit\" AND eventMessage CONTAINS \"rejecting\""
		let arguments = ["show", "--last", "30s", "--style", "compact", "--predicate", predicate]
		guard let log = try? runner.run("/usr/bin/log", arguments) else {
			return nil
		}
		return Self.rejectionReason(for: path, log: String(decoding: log, as: UTF8.self))
	}

	static func rejectionReason(for path: String, log: String) -> String? {
		let line = log.split(separator: "\n").last { $0.contains("rejecting") && $0.contains("[\(path)]") }
		guard let line, let end = line.range(of: "[\(path)]")?.upperBound else {
			return nil
		}
		let reason = line[end...].trimmingCharacters(in: CharacterSet(charactersIn: ": "))
		return reason.isEmpty ? nil : "The system log says: \(reason)"
	}
}
