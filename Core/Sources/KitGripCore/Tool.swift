import Foundation
import os

/// Runs a command-line tool to completion.
public protocol ToolRunning: Sendable {
	func run(_ path: String, _ arguments: [String]) throws -> Data
}

public struct ProcessRunner: ToolRunning {
	private let timeout: TimeInterval

	public init(timeout: TimeInterval = 60) {
		self.timeout = timeout
	}

	public func run(_ path: String, _ arguments: [String]) throws -> Data {
		let process = Process()
		let output = Pipe()
		let errors = Pipe()
		process.executableURL = URL(fileURLWithPath: path)
		process.arguments = arguments
		process.standardInput = FileHandle.nullDevice
		process.standardOutput = output
		process.standardError = errors
		try process.run()
		// Either stream can exceed its pipe buffer, so both are read at once, before waiting for the exit.
		let deadline = DispatchTime.now() + timeout
		let streams = [Stream(output), Stream(errors)]
		let contents = streams.compactMap { $0.contents(by: deadline) }
		guard contents.count == streams.count else {
			process.terminate()
			throw KitGripError.toolFailed("\((path as NSString).lastPathComponent) did not answer.")
		}
		process.waitUntilExit()
		guard process.terminationStatus == 0 else {
			let detail = String(decoding: contents[1], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			throw KitGripError.toolFailed(detail.isEmpty ? "exit status \(process.terminationStatus)" : detail)
		}
		return contents[0]
	}
}

/// Reads a pipe to its end on a thread of its own. A shared queue can have no thread left while callers wait.
private final class Stream: Sendable {
	private let data = OSAllocatedUnfairLock(initialState: Data())
	private let done = DispatchSemaphore(value: 0)

	init(_ pipe: Pipe) {
		let file = pipe.fileHandleForReading
		Thread.detachNewThread { [data, done] in
			let contents = file.readDataToEndOfFile()
			data.withLock { $0 = contents }
			done.signal()
		}
	}

	func contents(by deadline: DispatchTime) -> Data? {
		done.wait(timeout: deadline) == .success ? data.withLock { $0 } : nil
	}
}
