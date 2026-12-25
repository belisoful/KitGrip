import Foundation


/// The kind of extension a plug-in provides, such as `FxPlug`.
public struct ExtensionPoint: Hashable, Comparable, Sendable {
	public let identifier: String

	public init(_ identifier: String) {
		self.identifier = identifier
	}

	/// Reads the kind from an Info.plist, on disk or as the registry stores it.
	init?(info: [String: Any]) {
		let current = info["NSExtension"] as? [String: Any] ?? [:]
		let attributes = current["NSExtensionAttributes"] as? [String: Any] ?? [:]
		let modern = info["EXAppExtensionAttributes"] as? [String: Any] ?? [:]
		let original = (info["PlugInKit"] as? [String: Any])?["Attributes"] as? [String: Any] ?? [:]
		let candidates = [
			current["NSExtensionPointIdentifier"],
			current["NSExtensionPointName"],
			attributes["NSExtensionPointName"],
			modern["EXExtensionPointIdentifier"],
			original["com.apple.protocol"],
		]
		guard let identifier = candidates.compactMap({ $0 as? String }).first(where: { !$0.isEmpty }) else {
			return nil
		}
		self.init(identifier)
	}

	public static let fxPlug = ExtensionPoint("FxPlug")
	public static let workflowExtension = ExtensionPoint("com.apple.FinalCut.WorkflowExtension")

	/// Whether Final Cut Pro or Motion loads this kind of extension.
	public var isProVideo: Bool {
		self == .fxPlug || self == .workflowExtension
	}

	/// Whether KitGrip has a name for the kind.
	var isKnown: Bool {
		Self.titles[identifier] != nil
	}

	public var title: String {
		Self.titles[identifier] ?? identifier.replacing(/^com\.apple\./, with: "")
	}

	public static func < (left: ExtensionPoint, right: ExtensionPoint) -> Bool {
		left.title.localizedStandardCompare(right.title) == .orderedAscending
	}

	private static let titles = [
		"FxPlug": "FxPlug",
		"com.apple.FinalCut.WorkflowExtension": "Final Cut Pro Workflow",
		"com.apple.AudioUnit": "Audio Unit",
		"com.apple.AudioUnit-UI": "Audio Unit (with view)",
		"com.apple.FinderSync": "Finder",
		"com.apple.Safari.extension": "Safari App Extension",
		"com.apple.Safari.web-extension": "Safari Web Extension",
		"com.apple.Safari.content-blocker": "Safari Content Blocker",
		"com.apple.appintents-extension": "App Intents",
		"com.apple.dt.Xcode.extension.source-editor": "Xcode Source Editor",
		"com.apple.fileprovider-nonui": "File Provider",
		"com.apple.intents-service": "Siri Intents",
		"com.apple.photo-editing": "Photo Editing",
		"com.apple.quicklook.preview": "Quick Look Preview",
		"com.apple.quicklook.thumbnail": "Quick Look Thumbnail",
		"com.apple.services": "Action",
		"com.apple.share-services": "Share",
		"com.apple.spotlight.import": "Spotlight Import",
		"com.apple.widgetkit-extension": "Widget",
	]
}
