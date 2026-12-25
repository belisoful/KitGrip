import Foundation
import Testing
@testable import KitGripCore

struct LocationTests {
	private func location(_ path: String, existing: [String]) -> Location {
		Location(path: path, exists: existing.contains)
	}

	@Test(arguments: [
		("/Applications/A.app/Contents/PlugIns/A.pluginkit", Location.installed),
		("/Users/me/Library/Developer/Xcode/DerivedData/A/A.pluginkit", .buildFolder),
		("/Users/me/A/build/Build/Products/Debug/A.pluginkit", .buildFolder),
		("/private/tmp/A.pluginkit", .temporary),
		("/private/var/folders/zz/A.pluginkit", .temporary),
		("/Users/me/.Trash/A.pluginkit", .trash),
	])
	func classifiesExistingPaths(path: String, expected: Location) {
		#expect(location(path, existing: [path]) == expected)
	}

	@Test func aMissingFileOnAnUnmountedDiskIsOffline() {
		#expect(location("/Volumes/Work/A.pluginkit", existing: []) == .offline)
		#expect(location("/Volumes/Work/A.pluginkit", existing: ["/Volumes/Work"]) == .missing)
		#expect(location("/Applications/A.pluginkit", existing: []) == .missing)
	}
}

struct PlugInTests {
	private func copy(
		_ identifier: String = "com.example.a", path: String = "/Applications/A.pluginkit", name: String = "A",
		container: String? = nil, election: Election = .automatic, active: Bool = true, location: Location = .installed
	) -> PlugInCopy {
		PlugInCopy(
			id: UUID().uuidString, identifier: identifier, version: "1", path: path, name: name,
			extensionPoint: .fxPlug, election: election, containerName: container, containerPath: nil,
			registered: nil, effects: ["Glow"], isActive: active, isUnused: !active, location: location)
	}

	@Test func onlyMissingTrashedOrUnusedBuildsAreStale() {
		#expect(copy(location: .missing).isStale)
		#expect(copy(location: .trash).isStale)
		#expect(copy(active: false, location: .buildFolder).isStale)
		#expect(copy(active: false, location: .temporary).isStale)
		#expect(!copy(active: true, location: .buildFolder).isStale)
		#expect(!copy(active: true, location: .temporary).isStale)
		#expect(!copy(active: false, location: .installed).isStale)
		#expect(!copy(active: false, location: .offline).isStale)
	}

	@Test func unregisteringProtectsTheCopyInUse() throws {
		func allows(_ copy: PlugInCopy) throws -> Bool {
			try #require(PlugIn(copies: [copy])).canUnregister(copy)
		}
		#expect(try !allows(copy(election: .use)))
		#expect(try allows(copy(election: .use, location: .missing)))
		#expect(try allows(copy(election: .automatic)))
		#expect(try !allows(copy("com.apple.InternalFiltersXPC")))
		#expect(try !allows(copy(path: "/System/Library/A.appex")))
		#expect(try allows(copy(path: "/usr/local/A.appex")))
	}

	@Test func searchCoversNamesIdentifiersAppsEffectsAndPaths() throws {
		let plugIn = try #require(PlugIn(copies: [copy(container: "Studio")]))
		for text in ["a", "EXAMPLE", "studio", "glow", "/applications", " "] {
			#expect(plugIn.matches(text))
		}
		#expect(!plugIn.matches("blur"))
	}

	@Test func lookupPrefersIdentifiersThenNamesThenApps() {
		let plugIns = PlugIn.grouping([
			copy("com.example.two", name: "Studio 2", container: "Studio 2"),
			copy("com.example.tracker", name: "Studio Tracker", container: "Studio 2"),
			copy("com.example.other", name: "Other", container: "Suite"),
			copy("com.example.more", name: "More", container: "Suite"),
		])
		func identifiers(_ text: String) -> [String] {
			switch Lookup(text, in: plugIns) {
			case .found(let plugIn): [plugIn.identifier]
			case .ambiguous(let matches): matches.map(\.identifier).sorted()
			case .none: []
			}
		}
		#expect(identifiers("com.example.two") == ["com.example.two"])
		#expect(identifiers("studio 2") == ["com.example.two"])
		#expect(identifiers("suite") == ["com.example.more", "com.example.other"])
		#expect(identifiers("nothing") == [])
	}
}
