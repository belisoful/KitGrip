import Foundation
import Testing
@testable import KitGripCore

struct RegistryTests {
	typealias Entry = FakePluginKit.Entry

	@Test func readsEveryFieldOfAnEntry() throws {
		let tool = FakePluginKit([Entry(identifier: "com.example.glow", path: "/usr/x/Glow XPC Service.pluginkit", election: 2)])
		let plugIn = try #require(try tool.registry.plugIns().first)
		#expect(plugIn.identifier == "com.example.glow")
		#expect(plugIn.name == "Glow")
		#expect(plugIn.election == .ignore)
		#expect(plugIn.extensionPoint == .fxPlug)
		#expect(plugIn.primary.effects == ["Glow"])
		#expect(plugIn.primary.containerName == "Host App")
		#expect(plugIn.primary.registered == Date(timeIntervalSince1970: 1_000))
	}

	@Test func readsAnEmptyRegistry() throws {
		#expect(try FakePluginKit().registry.plugIns().isEmpty)
	}

	@Test func rejectsOutputWithoutAPropertyList() {
		#expect(throws: KitGripError.unreadableRegistry) {
			try RegistryParser().entries(in: Data("something else".utf8))
		}
	}

	@Test func otherKindsKeepTheirBundleName() throws {
		let tool = FakePluginKit([Entry(identifier: "a", path: "/x/File XPC.appex", point: "com.apple.share-services")])
		#expect(try tool.registry.plugIns().first?.name == "Bundle Name")
	}

	@Test func queriesNameBothPlatformsSoFxPlugIsIncluded() throws {
		let tool = FakePluginKit()
		_ = try tool.registry.plugIns()
		#expect(tool.calls.allSatisfy { $0.contains("native") && $0.contains("maccatalyst") })
	}

	@Test func groupsCopiesWithTheActiveOneFirst() throws {
		let tool = FakePluginKit([
			Entry(identifier: "a", path: "/x/new.pluginkit", registered: 3_000, active: false),
			Entry(identifier: "a", path: "/x/used.pluginkit", registered: 1_000),
			Entry(identifier: "a", path: "/x/old.pluginkit", registered: 2_000, active: false),
			Entry(identifier: "b", path: "/x/other.pluginkit"),
		])
		let plugIns = try tool.registry.plugIns()
		#expect(plugIns.count == 2)
		#expect(plugIns.first { $0.id == "a" }?.copies.map(\.path)
			== ["/x/used.pluginkit", "/x/new.pluginkit", "/x/old.pluginkit"])
	}

	@Test(arguments: Election.settable) func electionAppliesToEveryCopy(_ election: Election) throws {
		let tool = FakePluginKit([
			Entry(identifier: "a", path: "/x/1.pluginkit"),
			Entry(identifier: "a", path: "/x/2.pluginkit", active: false),
		])
		try tool.registry.elect(election, identifier: "a")
		#expect(try tool.registry.plugIns()[0].copies.allSatisfy { $0.election == election })
	}

	@Test func electionThatMatchesNothingThrows() {
		#expect(throws: KitGripError.electionNotApplied("missing")) {
			try FakePluginKit().registry.elect(.use, identifier: "missing")
		}
	}

	@Test func registeringAnAppAddsEachPlugInInside() throws {
		let folder = try TemporaryFolder()
		try folder.makeDirectory("Host.app/Contents/PlugIns/One.pluginkit")
		try folder.makeDirectory("Host.app/Contents/Extensions/Two.appex")
		try folder.makeDirectory("Host.app/Contents/PlugIns/Notes.bundle")
		let tool = FakePluginKit()
		let added = try tool.registry.register(folder.path("Host.app"))
		#expect(added.map { ($0 as NSString).lastPathComponent } == ["One.pluginkit", "Two.appex"])
		#expect(tool.calls.filter { $0[0] == "-a" }.count == 2)
	}

	@Test func silentRejectionBecomesAnErrorWithTheLoggedReason() throws {
		let folder = try TemporaryFolder()
		try folder.makeDirectory("One.pluginkit")
		let path = folder.path("One.pluginkit")
		let tool = FakePluginKit(rejects: true, log: "pkd: rejecting; Ignoring mis-configured plugin at [\(path)]: no app.\n")
		#expect(throws: KitGripError.notRegistered(path: path, reason: "The system log says: no app.")) {
			try tool.registry.register(path)
		}
	}

	@Test func registeringReportsMissingAndEmptyPaths() throws {
		let folder = try TemporaryFolder()
		try folder.makeDirectory("Empty.app")
		#expect(throws: KitGripError.noSuchFile(folder.path("None.app"))) {
			try FakePluginKit().registry.register(folder.path("None.app"))
		}
		#expect(throws: KitGripError.noPlugIns(folder.path("Empty.app"))) {
			try FakePluginKit().registry.register(folder.path("Empty.app"))
		}
	}

	@Test func unregisteringRemovesOneCopy() throws {
		let tool = FakePluginKit([
			Entry(identifier: "a", path: "/x/1.pluginkit"),
			Entry(identifier: "a", path: "/x/2.pluginkit", active: false),
		])
		try tool.registry.unregister("/x/2.pluginkit")
		#expect(try tool.registry.plugIns()[0].copies.map(\.path) == ["/x/1.pluginkit"])
	}

	@Test func unregisteringThatDoesNotStickThrows() {
		let tool = FakePluginKit([Entry(identifier: "a", path: "/x/1.pluginkit")], ignoresRemoval: true)
		#expect(throws: KitGripError.stillRegistered("/x/1.pluginkit")) {
			try tool.registry.unregister("/x/1.pluginkit")
		}
	}

	@Test func processRunnerReadsLargeOutputAndReportsFailure() throws {
		let output = try ProcessRunner().run("/usr/bin/head", ["-c", "2000000", "/dev/zero"])
		#expect(output.count == 2_000_000)
		#expect(throws: KitGripError.self) {
			try ProcessRunner().run("/bin/ls", ["/no/such/folder"])
		}
	}
}
