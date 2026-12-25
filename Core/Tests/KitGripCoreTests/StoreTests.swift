import Foundation
import Testing
@testable import KitGripCore

/// Tests the app's store. `PlugInStore.swift` in this folder links to the app's source.
@MainActor
struct StoreTests {
	/// Runs one call to the stand-in slowly.
	private struct Slow: ToolRunning {
		let tool: FakePluginKit
		let isSlow: @Sendable (_ arguments: [String], _ call: Int) -> Bool

		func run(_ path: String, _ arguments: [String]) throws -> Data {
			let reply = try tool.run(path, arguments)
			if isSlow(arguments, tool.calls.count) {
				Thread.sleep(forTimeInterval: 0.5)
			}
			return reply
		}
	}

	private func store(_ tool: FakePluginKit, isSlow: @escaping @Sendable ([String], Int) -> Bool) -> PlugInStore {
		let slow = Slow(tool: tool, isSlow: isSlow)
		return PlugInStore(registry: Registry(runner: slow, attempts: 1, interval: 0, check: Candidate.init(unchecked:)) { _ in })
	}

	@Test func filesDroppedDuringAChangeAreAddedAfterIt() async throws {
		let folder = try TemporaryFolder()
		try folder.makeDirectory("One.app/Contents/PlugIns/One.pluginkit")
		let tool = FakePluginKit([.init(identifier: "a", path: "/usr/a.pluginkit")])
		let store = store(tool) { arguments, _ in arguments[0] == "-e" }
		await store.refresh()
		let plugIn = store.plugIns[0]
		let change = Task { await store.elect(.ignore, for: plugIn) }
		try await Task.sleep(for: .milliseconds(100))
		await store.add([URL(fileURLWithPath: folder.path("One.app"))])
		await change.value
		#expect(Set(store.plugIns.map(\.identifier)) == ["a", "added"])
		#expect(!store.isBusy)
	}

	@Test func aListReadBeforeAChangeIsNotShownAfterIt() async throws {
		let tool = FakePluginKit([.init(identifier: "a", path: "/usr/a.pluginkit")])
		let store = store(tool) { _, call in call == 3 }
		let plugIn = try #require(PlugIn.grouping(try RegistryParser().copies(
			all: FakePluginKit.reply([.init(identifier: "a", path: "/usr/a.pluginkit")]),
			active: FakePluginKit.reply([]), unfiltered: FakePluginKit.reply([]))).first)
		let poll = Task { await store.refresh() }
		try await Task.sleep(for: .milliseconds(100))
		await store.elect(.ignore, for: plugIn)
		await poll.value
		#expect(store.plugIns.first?.election == .ignore)
	}

	@Test func oneRefusalDoesNotStopTheOtherFiles() async throws {
		let folder = try TemporaryFolder()
		try folder.makeDirectory("One.pluginkit")
		try folder.makeDirectory("Two.pluginkit")
		let store = store(FakePluginKit(rejecting: folder.path("One.pluginkit"))) { _, _ in false }
		await store.register([folder.path("One.pluginkit"), folder.path("Two.pluginkit")])
		#expect(store.plugIns.flatMap(\.copies).map(\.path) == [folder.path("Two.pluginkit")])
		#expect(store.errorMessage?.contains("One.pluginkit") == true)
	}
}
