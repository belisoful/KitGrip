import KitGripCore
import SwiftUI

struct PlugInDetail: View {
	let plugIn: PlugIn

	var body: some View {
		Form {
			Section {
				ElectionPicker(plugIn: plugIn)
					.pickerStyle(.segmented)
			} header: {
				VStack(alignment: .leading, spacing: 2) {
					Text(plugIn.name).font(.title2.bold())
					Text(plugIn.identifier)
						.font(.callout)
						.foregroundStyle(.secondary)
						.textSelection(.enabled)
				}
				.padding(.bottom, 4)
			} footer: {
				Text("Default lets macOS decide. The choice applies to every copy of the plug-in.")
					.foregroundStyle(.secondary)
			}
			Section {
				LabeledContent("Kind", value: plugIn.extensionPoint.title)
				if !plugIn.primary.effects.isEmpty {
					LabeledContent("Effects", value: plugIn.primary.effects.formatted())
				}
			}
			Section(plugIn.copies.count == 1 ? "Copy" : "\(plugIn.copies.count) Copies") {
				ForEach(plugIn.copies) { copy in
					CopyRow(plugIn: plugIn, copy: copy)
				}
			}
		}
		.formStyle(.grouped)
	}
}

private struct CopyRow: View {
	@Environment(PlugInStore.self) private var store
	let plugIn: PlugIn
	let copy: PlugInCopy

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 6) {
				Text(copy.containerName ?? copy.name)
				if copy.isActive {
					Badge(text: "In use", color: .green)
				}
				if copy.location != .installed {
					Badge(text: copy.location.title, color: copy.needsAttention ? .orange : .secondary)
				}
			}
			Text(copy.path)
				.font(.caption)
				.foregroundStyle(.secondary)
				.textSelection(.enabled)
			HStack {
				Text(facts)
					.font(.caption)
					.foregroundStyle(.secondary)
				Spacer()
				Button("Show in Finder") {
					NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: copy.path)])
				}
				.disabled(copy.location == .missing || copy.location == .offline)
				Button("Unregister") { Task { await store.unregister([copy]) } }
					.disabled(store.isBusy || !plugIn.canUnregister(copy))
					.help(help)
			}
			.controlSize(.small)
		}
		.padding(.vertical, 4)
	}

	private var facts: String {
		var facts = copy.version.isEmpty ? [] : ["Version \(copy.version)"]
		if let registered = copy.registered {
			facts.append("Registered \(registered.formatted(date: .abbreviated, time: .shortened))")
		}
		return facts.joined(separator: " · ")
	}

	private var help: String {
		if plugIn.canUnregister(copy) {
			return "Remove the registration. The file stays on disk."
		}
		return plugIn.isApple
			? "Apple supplies this plug-in, and its app may rely on it."
			: "This copy is in use. Change Use to Default or Ignore first."
	}
}

struct Badge: View {
	let text: String
	let color: Color

	var body: some View {
		Text(text)
			.font(.caption2.weight(.medium))
			.padding(.horizontal, 6)
			.padding(.vertical, 2)
			.foregroundStyle(color)
			.background(color.opacity(0.15), in: .capsule)
	}
}
