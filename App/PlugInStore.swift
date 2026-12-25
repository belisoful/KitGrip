import AppKit
import KitGripCore
import Observation

/// The plug-ins on screen and the actions on them.
@MainActor
@Observable
final class PlugInStore {
	enum Filter: Hashable {
		case proVideo
		case attention
		case all
		case point(ExtensionPoint)
	}

	private(set) var plugIns: [PlugIn] = []
	private(set) var hasLoaded = false
	private(set) var isBusy = false
	/// Host apps that were already running when a plug-in they load changed.
	private(set) var hostsToRestart: [String] = []

	var filter: Filter? = .proVideo
	var search = ""
	var selection: PlugIn.ID?
	var showsSystem = false
	var isChoosingFile = false
	var isCleaningUp = false
	/// Plug-ins the user is adding that have problems to show first.
	var review: [Candidate] = []
	var errorMessage: String?

	@ObservationIgnored private let registry = Registry()
	@ObservationIgnored private var lastHostChange: Date?
	private static let hosts = ["com.apple.FinalCut", "com.apple.motionapp"]

	/// The plug-ins the sidebar counts: macOS components appear only on request.
	var available: [PlugIn] {
		showsSystem ? plugIns : plugIns.filter { !$0.isSystem }
	}

	var points: [ExtensionPoint] {
		Set(available.map(\.extensionPoint)).sorted()
	}

	var visible: [PlugIn] {
		plugIns(in: filter ?? .proVideo).filter { $0.matches(search) }
	}

	var selected: PlugIn? {
		visible.first { $0.id == selection }
	}

	var staleCopies: [PlugInCopy] {
		plugIns.flatMap(\.staleCopies).filter { !$0.isSystem }
	}

	func plugIns(in filter: Filter) -> [PlugIn] {
		switch filter {
		case .proVideo: available.filter(\.extensionPoint.isProVideo)
		case .attention: available.filter(\.needsAttention)
		case .all: available
		case .point(let point): available.filter { $0.extensionPoint == point }
		}
	}

	func refresh() async {
		do {
			try await reload()
		} catch {
			report(error)
		}
	}

	/// Keeps the list current while the app is in front. A failed poll stays silent and is tried again.
	func poll() async {
		await refresh()
		while !Task.isCancelled {
			try? await Task.sleep(for: .seconds(5))
			if NSApp.isActive, !isBusy {
				try? await reload()
			}
		}
	}

	func elect(_ election: Election, for plugIn: PlugIn) async {
		await perform(affectsHosts: plugIn.extensionPoint.isProVideo) { registry in
			try registry.elect(election, identifier: plugIn.identifier)
		}
	}

	/// Validates dropped or chosen files. Plug-ins without problems register at once; the rest open a review.
	func add(_ urls: [URL]) async {
		let paths = urls.map(\.path)
		var candidates: [Candidate] = []
		await perform(affectsHosts: false) { registry in
			var found: [Candidate] = []
			var failures: [String] = []
			for path in paths {
				do {
					found += try registry.validate(path)
				} catch {
					failures.append(error.localizedDescription)
				}
			}
			return (found, failures)
		} then: { found, failures in
			candidates = found
			if !failures.isEmpty {
				errorMessage = failures.joined(separator: "\n")
			}
		}
		if candidates.contains(where: { !$0.issues.isEmpty }) {
			review = candidates
		} else if !candidates.isEmpty {
			await register(candidates.map(\.path))
		}
	}

	func register(_ paths: [String]) async {
		let before = Set(plugIns.flatMap(\.copies).map(\.path))
		var registered: [String] = []
		await perform(affectsHosts: true) { registry in
			try paths.flatMap { try registry.register($0) }
		} then: {
			registered = $0
		}
		let added = registered.first { !before.contains($0) } ?? registered.first
		reveal(plugIns.first { $0.copies.contains { $0.path == added } })
	}

	func unregister(_ copies: [PlugInCopy]) async {
		let paths = copies.map(\.path)
		let affectsHosts = copies.contains { $0.isActive && $0.extensionPoint.isProVideo }
		await perform(affectsHosts: affectsHosts) { registry in
			var failures: [String] = []
			for path in paths {
				do {
					try registry.unregister(path)
				} catch {
					failures.append(error.localizedDescription)
				}
			}
			if !failures.isEmpty {
				throw KitGripError.toolFailed(failures.joined(separator: "\n"))
			}
		}
	}

	private func perform<Result: Sendable>(
		affectsHosts: Bool,
		_ action: @escaping @Sendable (Registry) throws -> Result,
		then finish: (Result) -> Void = { _ in }
	) async {
		guard !isBusy else {
			return
		}
		isBusy = true
		defer { isBusy = false }
		let registry = registry
		do {
			let result = try await Task.detached { try action(registry) }.value
			if affectsHosts {
				lastHostChange = .now
			}
			finish(result)
		} catch {
			report(error)
		}
		await refresh()
	}

	private func reload() async throws {
		let registry = registry
		let latest = try await Task.detached { try registry.plugIns() }.value
		if latest != plugIns {
			plugIns = latest
		}
		hasLoaded = true
		updateHosts()
	}

	private func updateHosts() {
		guard let lastHostChange else {
			return
		}
		hostsToRestart = Self.hosts
			.flatMap(NSRunningApplication.runningApplications)
			.filter { ($0.launchDate ?? .distantPast) < lastHostChange }
			.compactMap(\.localizedName)
	}

	private func reveal(_ plugIn: PlugIn?) {
		guard let plugIn else {
			return
		}
		search = ""
		if !plugIns(in: filter ?? .proVideo).contains(plugIn) {
			filter = plugIn.extensionPoint.isProVideo ? .proVideo : .all
		}
		selection = plugIn.id
	}

	private func report(_ error: Error) {
		errorMessage = error.localizedDescription
	}
}
