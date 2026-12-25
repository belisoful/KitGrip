import Foundation
import Security

/// A plug-in bundle on disk, checked before it is registered.
public struct Candidate: Identifiable, Hashable, Sendable {
	public struct Issue: Hashable, Sendable {
		public enum Severity: Sendable {
			/// macOS rejects the plug-in or cannot run it.
			case error
			/// The plug-in registers, but something about it deserves a look.
			case warning
		}

		public let severity: Severity
		public let message: String

		static func error(_ message: String) -> Issue { Issue(severity: .error, message: message) }
		static func warning(_ message: String) -> Issue { Issue(severity: .warning, message: message) }
	}

	public let path: String
	public let name: String
	public let identifier: String?
	public let version: String?
	public let extensionPoint: ExtensionPoint?
	public internal(set) var issues: [Issue]

	public var id: String { path }
	public var isValid: Bool { !issues.contains { $0.severity == .error } }

	/// Checks the bundle at a canonical path. The rules follow what the registry daemon rejects.
	init(path: String) {
		let url = URL(fileURLWithPath: path)
		let fileName = url.deletingPathExtension().lastPathComponent
		self.path = path
		let plist = url.appendingPathComponent("Contents/Info.plist")
		guard
			let data = try? Data(contentsOf: plist),
			let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
		else {
			name = fileName
			identifier = nil
			version = nil
			extensionPoint = nil
			issues = [.error("Its Info.plist is missing or unreadable.")]
			return
		}
		let point = ExtensionPoint(info: info)
		name = PlugInName.make(fileName: fileName, info: info, point: point)
		identifier = (info["CFBundleIdentifier"] as? String).flatMap { $0.isEmpty ? nil : $0 }
		version = info["CFBundleShortVersionString"] as? String ?? info["CFBundleVersion"] as? String
		extensionPoint = point
		issues = []

		if identifier == nil {
			issues.append(.error("It has no bundle identifier."))
		}
		if point == nil {
			issues.append(.error("Its Info.plist does not say what kind of plug-in it is."))
		}
		if PlugInFinder.containingApp(of: path) == nil {
			issues.append(.error("It is not inside an app. macOS registers only plug-ins that an app contains."))
		}
		if let issue = Self.systemVersionIssue(info) {
			issues.append(issue)
		}
		let executable = (info["CFBundleExecutable"] as? String).map {
			url.appendingPathComponent("Contents/MacOS").appendingPathComponent($0)
		}
		if let issue = Self.executableIssue(executable) {
			issues.append(issue)
		}
		// Only an FxPlug bundle that declares itself in a PlugInKit dictionary may run without the sandbox.
		let isFxPlugBundle = ExtensionPoint(info: ["PlugInKit": info["PlugInKit"] ?? [:]]) == .fxPlug
		if let issue = Self.signatureIssue(url, requiresSandbox: !isFxPlugBundle) {
			issues.append(issue)
		}
		switch Location(path: path, exists: FileProbe.exists) {
		case .temporary: issues.append(.warning("It is in a temporary folder, which macOS clears."))
		case .trash: issues.append(.warning("It is in the Trash."))
		default: break
		}
	}

	private static func systemVersionIssue(_ info: [String: Any]) -> Issue? {
		guard let text = info["LSMinimumSystemVersion"] as? String else {
			return nil
		}
		let parts = text.split(separator: ".").map { $0.allSatisfy(\.isNumber) ? Int($0) ?? .max : 0 } + [0, 0, 0]
		let minimum = OperatingSystemVersion(majorVersion: parts[0], minorVersion: parts[1], patchVersion: parts[2])
		return ProcessInfo.processInfo.isOperatingSystemAtLeast(minimum) ? nil : .error("It requires macOS \(text).")
	}

	private static func executableIssue(_ executable: URL?) -> Issue? {
		guard let executable, FileProbe.exists(executable.path) else {
			return .error("Its executable is missing.")
		}
		guard FileManager.default.isExecutableFile(atPath: executable.path) else {
			return .error("Its executable does not have permission to run.")
		}
		let list = CFBundleCopyExecutableArchitecturesForURL(executable as CFURL) as? [Int] ?? []
		let intel = list.contains(NSBundleExecutableArchitectureX86_64)
		let arm = list.contains(NSBundleExecutableArchitectureARM64)
		guard intel || arm else {
			return .error("Its executable does not run on this Mac.")
		}
		#if arch(arm64)
		return arm ? nil : .warning("It is built only for Intel Macs, so it needs Rosetta.")
		#else
		return intel ? nil : .error("It is built only for Apple silicon.")
		#endif
	}

	private static func signatureIssue(_ url: URL, requiresSandbox: Bool) -> Issue? {
		var code: SecStaticCode?
		guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
			return .error("Its code signature cannot be read.")
		}
		let status = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), nil)
		guard status != errSecCSUnsigned else {
			return .error("It is not signed.")
		}
		guard status == errSecSuccess else {
			let reason = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
			return .error("Its code signature is not valid: \(reason)")
		}
		guard requiresSandbox else {
			return nil
		}
		var details: CFDictionary?
		SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &details)
		let entitlements = (details as? [String: Any])?[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
		return entitlements?["com.apple.security.app-sandbox"] as? Bool == true
			? nil
			: .error("It does not use the App Sandbox, which macOS requires for this kind of plug-in.")
	}
}

enum PlugInName {
	/// The name to show for a bundle.
	///
	/// An FxPlug bundle names its XPC service internally. The file name is the one its developer chose.
	static func make(fileName: String, info: [String: Any], point: ExtensionPoint?) -> String {
		if point == .fxPlug {
			let name = fileName.replacing(/\s*XPC(\s*Service)?$/, with: "")
			return name.isEmpty ? fileName : name
		}
		let names = [info["CFBundleDisplayName"], info["CFBundleName"]].compactMap { $0 as? String }
		return names.first { !$0.isEmpty } ?? fileName
	}
}
