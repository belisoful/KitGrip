extension String {
	/// The text with control characters replaced, so a plug-in's name cannot send commands to the terminal.
	func shown(keepingLines: Bool = false) -> String {
		var result = UnicodeScalarView()
		for scalar in unicodeScalars {
			switch scalar.properties.generalCategory {
			case .control, .lineSeparator, .paragraphSeparator:
				result.append(keepingLines && scalar == "\n" ? scalar : "\u{FFFD}")
			case .format where scalar.properties.isBidiControl:
				result.append("\u{FFFD}")
			default:
				result.append(scalar)
			}
		}
		return String(result)
	}
}
