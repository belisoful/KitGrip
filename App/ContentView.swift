import KitGripCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
	@Environment(PlugInStore.self) private var store
	@State private var isDropTarget = false

	var body: some View {
		@Bindable var store = store
		NavigationSplitView {
			Sidebar()
				.navigationSplitViewColumnWidth(min: 200, ideal: 230)
		} content: {
			PlugInList()
				.navigationSplitViewColumnWidth(min: 340, ideal: 420)
		} detail: {
			Group {
				if let plugIn = store.selected {
					PlugInDetail(plugIn: plugIn)
				} else {
					ContentUnavailableView(
						"No Plug-in Selected",
						systemImage: "powerplug",
						description: Text("Select a plug-in, or drop an app here to register the plug-ins inside it.")
					)
				}
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)
		}
		.searchable(text: $store.search, prompt: "Name, identifier, effect, or path")
		.toolbar {
			ToolbarItemGroup {
				if store.isBusy {
					ProgressView().controlSize(.small)
				}
				Button("Clean Up", systemImage: "sparkles") { store.isCleaningUp = true }
					.help("Unregister stale copies")
				Button("Register", systemImage: "plus") { store.isChoosingFile = true }
					.help("Register the plug-ins in an app")
			}
		}
		.overlay {
			FileDropArea(isTargeted: $isDropTarget) { urls in
				Task { await store.add(urls) }
			}
		}
		.overlay {
			if isDropTarget {
				RoundedRectangle(cornerRadius: 10)
					.strokeBorder(.tint, lineWidth: 3)
					.padding(4)
					.allowsHitTesting(false)
			}
		}
		.fileImporter(
			isPresented: $store.isChoosingFile,
			allowedContentTypes: [.applicationBundle, .bundle],
			allowsMultipleSelection: true
		) { result in
			if case .success(let urls) = result {
				Task { await store.add(urls) }
			}
		}
		.sheet(isPresented: $store.isCleaningUp) {
			CleanUpSheet()
		}
		.sheet(isPresented: Binding(get: { !store.review.isEmpty }, set: { if !$0 { store.review = [] } })) {
			ReviewSheet(candidates: store.review)
		}
		.alert("KitGrip", isPresented: Binding(
			get: { store.errorMessage != nil },
			set: { if !$0 { store.errorMessage = nil } }
		)) {
			Button("OK") {}
		} message: {
			Text(store.errorMessage ?? "")
		}
		.task { await store.poll() }
	}
}

private struct Sidebar: View {
	@Environment(PlugInStore.self) private var store

	var body: some View {
		@Bindable var store = store
		List(selection: $store.filter) {
			row("Final Cut Pro & Motion", "film", .proVideo)
			row("Needs Attention", "exclamationmark.triangle", .attention)
			row("All Plug-ins", "square.grid.2x2", .all)
			Section("Kinds") {
				ForEach(store.points, id: \.self) { point in
					row(point.title, "puzzlepiece.extension", .point(point))
						.help(point.identifier)
				}
			}
		}
		.safeAreaInset(edge: .bottom) {
			Toggle("Show macOS components", isOn: $store.showsSystem)
				.controlSize(.small)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(12)
		}
	}

	private func row(_ title: String, _ image: String, _ filter: PlugInStore.Filter) -> some View {
		Label(title, systemImage: image)
			.lineLimit(1)
			.truncationMode(.middle)
			.badge(store.plugIns(in: filter).count)
			.tag(filter)
	}
}

private struct PlugInList: View {
	@Environment(PlugInStore.self) private var store

	var body: some View {
		@Bindable var store = store
		ScrollViewReader { list in
			List(store.visible, selection: $store.selection) { plugIn in
				PlugInRow(plugIn: plugIn)
			}
			.onChange(of: store.selection) { _, selection in
				list.scrollTo(selection)
			}
		}
		.overlay {
			if !store.hasLoaded {
				ProgressView()
			} else if store.visible.isEmpty {
				if store.search.isEmpty {
					ContentUnavailableView("No Plug-ins", systemImage: "powerplug")
				} else {
					ContentUnavailableView.search(text: store.search)
				}
			}
		}
		.safeAreaInset(edge: .bottom) {
			if !store.hostsToRestart.isEmpty {
				Label(
					"Restart \(store.hostsToRestart.formatted()) to see your changes.",
					systemImage: "arrow.clockwise"
				)
				.font(.callout)
				.frame(maxWidth: .infinity)
				.padding(10)
				.background(.bar)
			}
		}
	}
}

private struct PlugInRow: View {
	@Environment(PlugInStore.self) private var store
	let plugIn: PlugIn

	var body: some View {
		HStack {
			VStack(alignment: .leading, spacing: 2) {
				HStack(spacing: 6) {
					Text(plugIn.name)
						.lineLimit(1)
						.foregroundStyle(plugIn.election == .ignore ? .secondary : .primary)
					if plugIn.needsAttention {
						Image(systemName: "exclamationmark.triangle.fill")
							.foregroundStyle(.orange)
							.imageScale(.small)
							.help(plugIn.copies.first(where: \.needsAttention)?.location.title ?? "")
					}
				}
				Text(subtitle)
					.font(.caption)
					.foregroundStyle(.secondary)
					.lineLimit(1)
					.truncationMode(.middle)
			}
			Spacer()
			ElectionPicker(plugIn: plugIn)
				.pickerStyle(.menu)
				.labelsHidden()
				.fixedSize()
		}
		.padding(.vertical, 2)
	}

	private var subtitle: String {
		plugIn.copies.count > 1 ? "\(plugIn.copies.count) copies · \(plugIn.identifier)" : plugIn.identifier
	}
}

/// Shows and changes whether hosts load a plug-in. Ignoring an Apple plug-in asks first.
struct ElectionPicker: View {
	@Environment(PlugInStore.self) private var store
	@State private var isConfirming = false
	let plugIn: PlugIn

	var body: some View {
		// Passing `choose` itself as the setter crashes the Swift 6.3 compiler.
		Picker("Load this plug-in", selection: Binding(get: { plugIn.election }, set: { choose($0) })) {
			ForEach(choices, id: \.self) { Text($0.title).tag($0) }
		}
		.disabled(store.isBusy)
		.confirmationDialog("Ignore \(plugIn.name)?", isPresented: $isConfirming) {
			Button("Ignore", role: .destructive) { elect(.ignore) }
		} message: {
			Text("Apple supplies this plug-in, and its app may rely on it. You can set it back to Default.")
		}
	}

	private var choices: [Election] {
		Election.settable.contains(plugIn.election) ? Election.settable : Election.settable + [plugIn.election]
	}

	private func choose(_ election: Election) {
		guard election != plugIn.election else {
			return
		}
		if election == .ignore, plugIn.isApple {
			isConfirming = true
		} else {
			elect(election)
		}
	}

	private func elect(_ election: Election) {
		Task { await store.elect(election, for: plugIn) }
	}
}
