import KitGripCore
import SwiftUI

/// Lists stale copies and unregisters the checked ones.
struct CleanUpSheet: View {
	@Environment(PlugInStore.self) private var store
	@Environment(\.dismiss) private var dismiss
	@State private var kept: Set<PlugInCopy.ID> = []

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Clean Up").font(.title2.bold())
			Text("""
				These registrations point to missing files, the Trash, or left-over builds that no host loads. \
				Unregistering them deletes no files.
				""")
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
			if store.staleCopies.isEmpty {
				ContentUnavailableView("Nothing to Clean Up", systemImage: "checkmark.circle")
					.frame(maxHeight: .infinity)
			} else {
				List(store.staleCopies) { copy in
					Toggle(isOn: isIncluded(copy)) {
						VStack(alignment: .leading, spacing: 2) {
							HStack(spacing: 6) {
								Text(copy.name)
								Badge(text: copy.location.title, color: .orange)
							}
							Text(copy.path)
								.font(.caption)
								.foregroundStyle(.secondary)
								.lineLimit(1)
								.truncationMode(.middle)
								.help(copy.path)
						}
					}
				}
				.listStyle(.bordered)
			}
			HStack {
				Spacer()
				Button(store.staleCopies.isEmpty ? "Done" : "Cancel", role: .cancel) { dismiss() }
					.keyboardShortcut(.cancelAction)
				if !store.staleCopies.isEmpty {
					Button("Unregister \(chosen.count)") {
						let copies = chosen
						dismiss()
						Task { await store.unregister(copies) }
					}
					.keyboardShortcut(.defaultAction)
					.disabled(chosen.isEmpty || store.isBusy)
				}
			}
		}
		.padding(20)
		.frame(width: 580, height: 420)
	}

	private var chosen: [PlugInCopy] {
		store.staleCopies.filter { !kept.contains($0.id) }
	}

	private func isIncluded(_ copy: PlugInCopy) -> Binding<Bool> {
		Binding {
			!kept.contains(copy.id)
		} set: { included in
			if included {
				kept.remove(copy.id)
			} else {
				kept.insert(copy.id)
			}
		}
	}
}
