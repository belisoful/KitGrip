import Foundation
import Testing
@testable import KitGripCore

struct CandidateTests {
	/// Builds a signed plug-in from a system tool, with changes made before or after signing.
	private func errors(
		in container: String = "Host.app/Contents/PlugIns",
		kind: String = "appex",
		sandboxed: Bool = true,
		signed: Bool = true,
		edit: (inout [String: Any]) -> Void = { _ in },
		afterSigning: (String) throws -> Void = { _ in }
	) throws -> [String] {
		let folder = try TemporaryFolder()
		let bundle = "\(container)/Test.\(kind)"
		try folder.makeDirectory("\(bundle)/Contents/MacOS")
		let executable = folder.path("\(bundle)/Contents/MacOS/Test")
		try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: executable)
		var info: [String: Any] = [
			"CFBundleIdentifier": "com.example.test",
			"CFBundleExecutable": "Test",
			"CFBundlePackageType": "XPC!",
			"LSMinimumSystemVersion": "14.0",
			"NSExtension": ["NSExtensionPointIdentifier": "com.apple.share-services"],
		]
		edit(&info)
		try write(info, to: folder.path("\(bundle)/Contents/Info.plist"))
		if signed {
			let entitlements = folder.path("entitlements.plist")
			try write(["com.apple.security.app-sandbox": sandboxed], to: entitlements)
			_ = try ProcessRunner().run(
				"/usr/bin/codesign", ["-f", "-s", "-", "--entitlements", entitlements, folder.path(bundle)])
		} else {
			_ = try ProcessRunner().run("/usr/bin/codesign", ["--remove-signature", executable])
		}
		try afterSigning(folder.path(bundle))
		return Candidate(path: folder.path(bundle)).issues.filter { $0.severity == .error }.map(\.message)
	}

	private func write(_ plist: [String: Any], to path: String) throws {
		try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
			.write(to: URL(fileURLWithPath: path))
	}

	@Test func acceptsASoundPlugIn() throws {
		#expect(try errors() == [])
	}

	@Test func acceptsAnFxPlugBundleWithoutTheSandbox() throws {
		let found = try errors(kind: "pluginkit", sandboxed: false) {
			$0["NSExtension"] = nil
			$0["PlugInKit"] = ["Attributes": ["com.apple.protocol": "FxPlug"]]
		}
		#expect(found == [])
	}

	@Test func requiresTheSandboxForExtensions() throws {
		#expect(try errors(sandboxed: false).first?.contains("App Sandbox") == true)
	}

	@Test func onlyTheFxPlugKindMaySkipTheSandbox() throws {
		let dictionaries: [[String: Any]] = [[:], ["Attributes": ["com.apple.protocol": "other"]]]
		for dictionary in dictionaries {
			let found = try errors(sandboxed: false) { $0["PlugInKit"] = dictionary }
			#expect(found.first?.contains("App Sandbox") == true)
		}
	}

	@Test func requiresAContainingApp() throws {
		#expect(try errors(in: "Loose").first?.contains("not inside an app") == true)
	}

	@Test func requiresASignature() throws {
		#expect(try errors(signed: false) == ["It is not signed."])
	}

	@Test func detectsChangesAfterSigning() throws {
		let found = try errors(afterSigning: { bundle in
			let path = "\(bundle)/Contents/Info.plist"
			let text = try String(contentsOfFile: path, encoding: .utf8)
			try text.replacing("com.example.test", with: "com.example.changed")
				.write(toFile: path, atomically: true, encoding: .utf8)
		})
		#expect(found.count == 1)
		#expect(found.first?.contains("signature is not valid") == true)
	}

	@Test func requiresAnIdentifierKindAndSystemVersion() throws {
		#expect(try errors { $0["NSExtension"] = nil } == ["Its Info.plist does not say what kind of plug-in it is."])
		#expect(try errors { $0["LSMinimumSystemVersion"] = "99.0" } == ["It requires macOS 99.0."])
		let huge = "99999999999999999999"
		#expect(try errors { $0["LSMinimumSystemVersion"] = huge } == ["It requires macOS \(huge)."])
		#expect(try errors { $0["CFBundleIdentifier"] = "" }.contains("It has no bundle identifier."))
	}

	@Test func reportsAMissingExecutableAndInfoPlist() throws {
		let noExecutable = try errors(afterSigning: { try FileManager.default.removeItem(atPath: "\($0)/Contents/MacOS/Test") })
		#expect(noExecutable.contains("Its executable is missing."))
		let noPermission = try errors(afterSigning: {
			try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: "\($0)/Contents/MacOS/Test")
		})
		#expect(noPermission.contains("Its executable does not have permission to run."))
		let noInfo = try errors(afterSigning: { try FileManager.default.removeItem(atPath: "\($0)/Contents/Info.plist") })
		#expect(noInfo == ["Its Info.plist is missing or unreadable."])
	}

	@Test func validationWarnsAboutAnotherCopy() throws {
		let folder = try TemporaryFolder()
		try folder.makeDirectory("One.pluginkit/Contents")
		try write(["CFBundleIdentifier": "a"], to: folder.path("One.pluginkit/Contents/Info.plist"))
		let tool = FakePluginKit([.init(identifier: "a", path: "/x/Other.pluginkit")])
		let issues = try tool.registry.validate(folder.path("One.pluginkit"))[0].issues
		#expect(issues.map(\.message) == ["Another copy is already registered: /x/Other.pluginkit."])
	}

	@Test func validationWarnsAboutAnUnknownKind() throws {
		let folder = try TemporaryFolder()
		func issues(_ point: String) throws -> [String] {
			try folder.makeDirectory("One.appex/Contents")
			try write(["NSExtension": ["NSExtensionPointIdentifier": point]], to: folder.path("One.appex/Contents/Info.plist"))
			return try FakePluginKit().registry.validate(folder.path("One.appex"))[0].issues.map(\.message)
		}
		#expect(try issues("com.example.typo").first?.contains("com.example.typo") == true)
		#expect(try issues("FxPlug") == [])
	}

	@Test func registeringAnInvalidPlugInChangesNothing() throws {
		let folder = try TemporaryFolder()
		try folder.makeDirectory("Bad.pluginkit")
		let tool = FakePluginKit()
		let registry = Registry(runner: tool, attempts: 1, interval: 0) { _ in }
		#expect(throws: KitGripError.self) {
			try registry.register(folder.path("Bad.pluginkit"))
		}
		#expect(!tool.calls.contains { $0[0] == "-a" })
	}
}
