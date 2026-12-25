struct UsageError: Error {
	let message: String

	init(_ message: String) {
		self.message = message
	}
}

/// The command's words, taken one at a time. Options can appear anywhere before `--`.
struct Arguments {
	private static let optionsWithValues: Set = ["--point"]

	private var words: [String]
	/// The words after `--`, which are never options.
	private var literals: [String] = []

	init(_ words: [String]) {
		self.words = words
		if let end = words.firstIndex(of: "--") {
			self.words = Array(words[..<end])
			literals = Array(words[(end + 1)...])
		}
	}

	mutating func flag(_ names: String...) -> Bool {
		let count = words.count
		words.removeAll(where: names.contains)
		return words.count < count
	}

	mutating func option(_ name: String) throws -> String? {
		guard let index = words.firstIndex(of: name) else {
			return nil
		}
		guard index + 1 < words.count, !words[index + 1].hasPrefix("-") else {
			throw UsageError("\(name) needs a value")
		}
		let value = words[index + 1]
		words.removeSubrange(index...(index + 1))
		return value
	}

	/// Takes the first word that is neither an option nor the value of one.
	mutating func command() throws -> String? {
		let index = words.indices.first { index in
			!words[index].hasPrefix("-") && (index == 0 || !Self.optionsWithValues.contains(words[index - 1]))
		}
		guard let index else {
			_ = try rest()
			return nil
		}
		return words.remove(at: index)
	}

	/// The remaining words. Call after reading every option the command takes.
	func rest() throws -> [String] {
		if let unknown = words.first(where: { $0.hasPrefix("-") }) {
			throw UsageError("Unknown option: \(unknown)")
		}
		return words + literals
	}

	func rest(orUsage usage: String) throws -> [String] {
		let words = try rest()
		guard !words.isEmpty, !words.contains("") else {
			throw UsageError("Usage: kitgrip \(usage)")
		}
		return words
	}

	func finish() throws {
		if let extra = try rest().first {
			throw UsageError("Unexpected argument: \(extra)")
		}
	}
}
