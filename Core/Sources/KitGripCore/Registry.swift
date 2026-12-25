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
	/// Nothing is registered when any of the plug-ins is invalid.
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
		for bundle in bundles {
			guard try settles({ try isRegistered(bundle) }) else {
				throw KitGripError.notRegistered(path: bundle, reason: rejectionReason(for: bundle))
			}
		}
		return bundles
	}

	/// Removes the registration of one bundle. The bundle stays on disk.
	///
	/// The path can name a bundle that is already deleted.
	public func unregister(_ path: String) throws {
		_ = try pluginkit(["-r", path])
		guard try settles({ try !isRegistered(path) }) else {
			throw KitGripError.stillRegistered(path)
		}
	}

	/// The forms a path can take in the registry: as given, and with symbolic links resolved.
	public static func spellings(of path: String) -> Set<String> {
		[URL(fileURLWithPath: (path as NSString).expandingTildeInPath).path, FileProbe.canonical(path)]
	}

	private func copies(matching filter: [String]) throws -> [PlugInCopy] {
		let query = ["--raw", "-m"] + Self.platforms + filter
		return try RegistryParser().copies(all: pluginkit(query + ["-A", "-D"]), active: pluginkit(query))
	}

	private func isRegistered(_ path: String) throws -> Bool {
		let all = try pluginkit(["--raw", "-m"] + Self.platforms + ["-A", "-D"])
		return try RegistryParser().entries(in: all).contains { $0["path"] as? String == path }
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
