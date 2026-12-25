import Foundation
import os
@testable import KitGripCore

extension Candidate {
	/// A candidate that passes, for tests of the registry calls alone.
	init(unchecked path: String) {
		self.init(path: path)
		issues = []
	}
}

/// A `pluginkit` with an in-memory registry that prints the real tool's raw reply format.
final class FakePluginKit: ToolRunning {
	struct Entry: Sendable {
		var uuid = UUID().uuidString
		var identifier: String
		var path: String
		var version = "1.0"
		var election: Int?
		var registered = 1_000
		var active = true
		/// Whether only the query without a platform lists it.
		var leftOver = false
		/// Extra text for the Info.plist, in the reply's own format.
		var info = ""
		var point = "FxPlug"
	}

	struct State: Sendable {
		var entries: [Entry]
		var calls: [[String]] = []
		var rejects = false
		var rejectedPath: String?
		var ignoresRemoval = false
		var log = ""
	}

	private let state: OSAllocatedUnfairLock<State>

	init(_ entries: [Entry] = [], rejects: Bool = false, rejecting path: String? = nil, ignoresRemoval: Bool = false, log: String = "") {
		let initial = State(entries: entries, rejects: rejects, rejectedPath: path, ignoresRemoval: ignoresRemoval, log: log)
		state = OSAllocatedUnfairLock(initialState: initial)
	}

	var calls: [[String]] { state.withLock(\.calls) }

	var registry: Registry {
		Registry(runner: self, attempts: 2, interval: 0, check: Candidate.init(unchecked:)) { _ in }
	}

	func run(_ path: String, _ arguments: [String]) throws -> Data {
		state.withLock { state in
			state.calls.append(arguments)
			if path == "/usr/bin/log" {
				return Data(state.log.utf8)
			}
			let identifier = arguments.firstIndex(of: "-i").map { arguments[$0 + 1] }
			let matches = { (entry: Entry) in identifier == nil || entry.identifier == identifier }
			switch arguments[0] {
			case "-e":
				let value = ["default": 0, "use": 1, "ignore": 2][arguments[1]]
				for index in state.entries.indices where matches(state.entries[index]) {
					state.entries[index].election = value
				}
			case "-a":
				if !state.rejects, arguments[1] != state.rejectedPath {
					state.entries.append(Entry(identifier: "added", path: arguments[1]))
				}
			case "-r":
				if !state.ignoresRemoval {
					state.entries.removeAll { $0.path == arguments[1] }
				}
			default:
				let all = arguments.contains("-D")
				let platform = arguments.contains("-P")
				return Self.reply(state.entries.filter { matches($0) && (all || $0.active) && !(platform && $0.leftOver) })
			}
			return Data()
		}
	}

	static func reply(_ entries: [Entry]) -> Data {
		let items = entries.map { entry in
			"""
			    {
			        annotations = { \(entry.election.map { "election = \($0);" } ?? "") };
			        bundleInfo = {
			            CFBundleName = "Bundle Name"; \(entry.info)
			            NSExtension = { NSExtensionAttributes = { NSExtensionPointName = "\(entry.point)"; }; };
			            ProPlugPlugInList = (
			                { displayName = "Glow::FxPlug Name"; protocolNames = ( FxFilter ); },
			                { displayName = "GlowOSC::FxPlug Name"; protocolNames = ( FxOnScreenControl ); }
			            );
			        };
			        identifier = "\(entry.identifier)";
			        lastmodified = \(entry.registered);
			        localizedContainingDisplayName = "Host App";
			        path = "\(entry.path)";
			        uuid = "\(entry.uuid)";
			        version = "\(entry.version)";
			    }
			"""
		}
		let header = "<OS_xpc_dictionary: <dictionary: 0x1> { count = 1, contents =\n\t(debug)\n}>\n"
		return Data((header + "(\n" + items.joined(separator: ",\n") + "\n)\n").utf8)
	}
}
