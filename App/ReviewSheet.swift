import KitGripCore
import SwiftUI

/// Shows what validation found and adds the plug-ins that can be registered.
struct ReviewSheet: View {
	@Environment(PlugInStore.self) private var store
	@Environment(\.dismiss) private var dismiss
	let candidates: [Candidate]

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Add Plug-ins").font(.title2.bold())
			List(candidates) { candidate in
				VStack(alignment: .leading, spacing: 4) {
					Label {
						Text(candidate.name).bold()
						if let point = candidate.extensionPoint {
							Text(point.title).foregroundStyle(.secondary)
						}
					} icon: {
						Image(systemName: candidate.isValid ? "checkmark.circle.fill" : "xmark.octagon.fill")
							.foregroundStyle(candidate.isValid ? .green : .red)
					}
					Text(candidate.path)
						.font(.caption)
						.foregroundStyle(.secondary)
						.lineLimit(1)
						.truncationMode(.middle)
						.help(candidate.path)
					ForEach(candidate.issues, id: \.self) { issue in
						Label(issue.message, systemImage: issue.severity == .error ? "xmark" : "exclamationmark.triangle")
							.font(.callout)
							.foregroundStyle(issue.severity == .error ? .red : .orange)
							.fixedSize(horizontal: false, vertical: true)
					}
				}
				.padding(.vertical, 4)
			}
			.listStyle(.bordered)
			HStack {
				Spacer()
				Button(valid.isEmpty ? "Close" : "Cancel", role: .cancel) { dismiss() }
					.keyboardShortcut(.cancelAction)
				if !valid.isEmpty {
					Button("Add \(valid.count)") {
						let paths = valid.map(\.path)
						dismiss()
						Task { await store.register(paths) }
					}
					.keyboardShortcut(.defaultAction)
				}
			}
		}
		.padding(20)
		.frame(width: 580, height: 400)
	}

	private var valid: [Candidate] {
		candidates.filter(\.isValid)
	}
}
