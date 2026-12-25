import Foundation

/// Locates plug-in bundles inside apps.
enum PlugInFinder {
	private static let plugInExtensions: Set<String> = ["appex", "pluginkit"]
	private static let folders = ["Contents/PlugIns", "Contents/Extensions"]

	/// The plug-in bundles at a path that names either a plug-in or an app that contains some.
	static func plugIns(at path: String) throws -> [String] {
		let path = FileProbe.canonical(path)
		guard FileProbe.exists(path) else {
			throw KitGripError.noSuchFile(path)
		}
		if isPlugIn(path) {
			return [path]
		}
		let found = folders.flatMap { folder in
			let folder = (path as NSString).appendingPathComponent(folder)
			let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
			return names.sorted().map { (folder as NSString).appendingPathComponent($0) }.filter(isPlugIn)
		}
		guard !found.isEmpty else {
			throw KitGripError.noPlugIns(path)
		}
		return found
	}

	/// The nearest app around a plug-in.
	static func containingApp(of plugIn: String) -> URL? {
		var url = URL(fileURLWithPath: plugIn)
		while url.path != "/" {
			if url.pathExtension.lowercased() == "app" {
				return url
			}
			url.deleteLastPathComponent()
		}
		return nil
	}

	private static func isPlugIn(_ path: String) -> Bool {
		plugInExtensions.contains((path as NSString).pathExtension.lowercased())
	}
}
