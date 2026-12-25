import SwiftUI

@main
struct KitGripApp: App {
	@State private var store = PlugInStore()

	var body: some Scene {
		Window("KitGrip", id: "main") {
			ContentView()
				.environment(store)
				.frame(minWidth: 860, minHeight: 440)
		}
		.defaultSize(width: 1080, height: 660)
		.commands {
			CommandGroup(replacing: .newItem) {
				Button("Register Plug-in…") { store.isChoosingFile = true }
					.keyboardShortcut("o")
				Button("Clean Up…") { store.isCleaningUp = true }
					.keyboardShortcut("k", modifiers: [.command, .shift])
			}
			CommandGroup(before: .toolbar) {
				Button("Refresh") { Task { await store.refresh() } }
					.keyboardShortcut("r")
			}
		}
	}
}
