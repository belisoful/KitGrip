import Foundation
@testable import KitGripCore

/// A folder that is removed with the object.
final class TemporaryFolder {
	private let root: String

	init() throws {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("KitGrip-\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
		root = FileProbe.canonical(url.path)
	}

	deinit {
		try? FileManager.default.removeItem(atPath: root)
	}

	func path(_ name: String) -> String {
		(root as NSString).appendingPathComponent(name)
	}

	func makeDirectory(_ name: String) throws {
		try FileManager.default.createDirectory(atPath: path(name), withIntermediateDirectories: true)
	}
}
