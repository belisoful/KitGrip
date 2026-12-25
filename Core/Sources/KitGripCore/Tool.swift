import Foundation

/// Runs a command-line tool to completion.
public protocol ToolRunning: Sendable {
	func run(_ path: String, _ arguments: [String]) throws -> Data
}

public struct ProcessRunner: ToolRunning {
	public init() {}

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
		// The registry reply exceeds the pipe buffer, so read it before waiting for the exit.
		let data = output.fileHandleForReading.readDataToEndOfFile()
		let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		process.waitUntilExit()
		guard process.terminationStatus == 0 else {
			let detail = message.trimmingCharacters(in: .whitespacesAndNewlines)
			throw KitGripError.toolFailed(detail.isEmpty ? "exit status \(process.terminationStatus)" : detail)
		}
		return data
	}
}
