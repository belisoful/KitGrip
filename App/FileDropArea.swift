import SwiftUI

/// Accepts files dropped anywhere on the area and lets clicks through to what is below.
///
/// One area covers every column of a split view, including its lists.
struct FileDropArea: NSViewRepresentable {
	@Binding var isTargeted: Bool
	let onDrop: ([URL]) -> Void

	func makeNSView(context: Context) -> DropView {
		let view = DropView()
		view.registerForDraggedTypes([.fileURL])
		return view
	}

	func updateNSView(_ view: DropView, context: Context) {
		view.onTarget = { isTargeted = $0 }
		view.onDrop = onDrop
	}

	final class DropView: NSView {
		var onTarget: (Bool) -> Void = { _ in }
		var onDrop: ([URL]) -> Void = { _ in }

		override func hitTest(_ point: NSPoint) -> NSView? {
			nil
		}

		override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
			// A sheet or an alert must be answered before anything else is added.
			guard window?.attachedSheet == nil, !files(sender).isEmpty else {
				return []
			}
			onTarget(true)
			return .copy
		}

		override func draggingExited(_ sender: (any NSDraggingInfo)?) {
			onTarget(false)
		}

		override func draggingEnded(_ sender: any NSDraggingInfo) {
			onTarget(false)
		}

		override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
			let files = files(sender)
			guard !files.isEmpty else {
				return false
			}
			onDrop(files)
			return true
		}

		private func files(_ info: any NSDraggingInfo) -> [URL] {
			let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
			return info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
		}
	}
}
