import Testing

/// Tests the command. `Arguments.swift`, `Commands.swift`, and `Shown.swift` in this folder link to its source,
/// because Xcode 26 cannot import a command-line tool into tests.
struct CommandTests {
	private func command(_ words: String...) throws -> String? {
		var arguments = Arguments(words)
		return try arguments.command()
	}

	@Test func optionsCanComeBeforeTheCommand() throws {
		#expect(try command("--json", "list") == "list")
		#expect(try command("--point", "FxPlug", "list", "glow") == "list")
		#expect(try command("list", "--point", "FxPlug") == "list")
		#expect(try command() == nil)
		#expect(throws: UsageError.self) { try command("-v") }
	}

	@Test func tablesKeepWholeNames() {
		let lines = Commands().table([["NAME", "X"], ["🎬🎬 Film", "1"], ["Cafe\u{301}", "2"]])
		#expect(lines == ["NAME     X", "🎬🎬 Film  1", "Cafe\u{301}     2"])
	}

	@Test func controlCharactersDoNotReachTheTerminal() {
		#expect("a\u{1b}[31mb\nc\u{202e}d".shown() == "a\u{FFFD}[31mb\u{FFFD}c\u{FFFD}d")
		#expect("a\nb\u{7}".shown(keepingLines: true) == "a\nb\u{FFFD}")
		#expect("Café 🎬 👩‍💻".shown() == "Café 🎬 👩‍💻")
	}
}
