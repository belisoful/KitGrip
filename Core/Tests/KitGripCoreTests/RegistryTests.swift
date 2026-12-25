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
		#expect(tool.calls.filter { $0.contains("-A") }.allSatisfy { $0.contains("native") && $0.contains("maccatalyst") })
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
		#expect(throws: KitGripError.notRegistered(paths: [path], reason: "The system log says: no app.", registered: [])) {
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

	@Test func aBinaryValueInOnePlugInDoesNotHideTheOthers() throws {
		let text = #"{length = 1, bytes = 0x00}"#
		let tool = FakePluginKit([
			Entry(identifier: "a", path: "/x/a.pluginkit", info: "One = {length = 3, bytes = 0x616263};"),
			Entry(identifier: "b", path: "/x/\(text).pluginkit", info: "Two = ({length = 40, bytes = 0x00010203 04050607 ... 24252627 }, {length = 0, bytes = 0x});"),
			Entry(identifier: "c", path: "/x/c.pluginkit", info: #"Quote = "a \" \#(text)";"#),
		])
		#expect(try tool.registry.plugIns().map(\.primary.path).sorted() == ["/x/a.pluginkit", "/x/c.pluginkit", "/x/\(text).pluginkit"])
	}

	@Test func aCopyInUseStaysInUseWhenItsUUIDChanges() throws {
		let path = "/Users/me/DerivedData/A.app/Contents/PlugIns/A.pluginkit"
		func reply(_ uuid: String) -> Data { FakePluginKit.reply([Entry(uuid: uuid, identifier: "a", path: path)]) }
		let parser = RegistryParser(exists: { _ in true })
		let copies = try parser.copies(all: reply("1"), active: reply("2"), unfiltered: reply("2"))
		#expect(copies.map(\.isActive) == [true])
	}

	@Test func aBuildIsStaleOnlyWhenAHostLoadsAnotherCopy() throws {
		let build = Entry(identifier: "a", path: "/Users/me/DerivedData/A.pluginkit", active: false)
		let installed = Entry(identifier: "a", path: "/Applications/A.pluginkit")
		let parser = RegistryParser(exists: { _ in true })
		func stale(_ all: [Entry], active: [Entry]) throws -> [String] {
			try parser.copies(all: FakePluginKit.reply(all), active: FakePluginKit.reply(active), unfiltered: FakePluginKit.reply([]))
				.filter(\.isStale).map(\.path)
		}
		#expect(try stale([build], active: []) == [])
		#expect(try stale([build, installed], active: [installed]) == [build.path])
	}

	@Test func entriesThatHostsCannotFindAreListedAndRemoved() throws {
		let entry = Entry(identifier: "a", path: "/x/a.pluginkit", leftOver: true)
		let tool = FakePluginKit([entry])
		#expect(try tool.registry.plugIns().first?.primary.isActive == false)
		try tool.registry.unregister(entry.path)
		#expect(try tool.registry.plugIns().isEmpty)
		#expect(throws: KitGripError.stillRegistered(entry.path)) {
			try FakePluginKit([entry], ignoresRemoval: true).registry.unregister(entry.path)
		}
	}

	@Test func aRefusalNamesThePlugInsThatWereRegistered() throws {
		let folder = try TemporaryFolder()
		let paths = ["One", "Two"].map { folder.path("Host.app/Contents/PlugIns/\($0).appex") }
		for name in ["One", "Two"] {
			try folder.makeDirectory("Host.app/Contents/PlugIns/\(name).appex")
		}
		#expect(throws: KitGripError.notRegistered(paths: [paths[1]], reason: nil, registered: [paths[0]])) {
			try FakePluginKit(rejecting: paths[1]).registry.register(folder.path("Host.app"))
		}
	}

	@Test func aDeletedFileResolvesThroughItsFolder() {
		#expect(Registry.spellings(of: "/tmp/no such/A.app").contains("/private/tmp/no such/A.app"))
		#expect(FileProbe.canonical("/") == "/")
	}

	@Test(.timeLimit(.minutes(1))) func processRunnerReadsLargeErrorOutput() throws {
		let output = try ProcessRunner().run("/bin/sh", ["-c", "head -c 300000 /dev/zero >&2; echo done"])
		#expect(String(decoding: output, as: UTF8.self) == "done\n")
	}

	@Test(.timeLimit(.minutes(1))) func processRunnerGivesUpOnAToolThatHangs() {
		#expect(throws: KitGripError.toolFailed("sleep did not answer.")) {
			try ProcessRunner(timeout: 0.2).run("/bin/sleep", ["30"])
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
