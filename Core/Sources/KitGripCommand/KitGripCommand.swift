import Foundation
import KitGripCore

@main
struct KitGripCommand {
	static let version = "0.1.0"

	static func main() {
		do {
			try run(Array(CommandLine.arguments.dropFirst()))
		} catch let error as UsageError {
			fail(error.message + "\nRun `kitgrip help` for the commands.", status: 2)
		} catch {
			fail(error.localizedDescription, status: 1)
		}
	}

	static func run(_ arguments: [String]) throws {
		var arguments = Arguments(arguments)
		if arguments.flag("--version") {
			return print(version)
		}
		if arguments.flag("--help", "-h") {
			return print(Help.text)
		}
		let commands = Commands()
		switch try arguments.command() ?? "help" {
		case "list", "ls": try commands.list(&arguments)
		case "info": try commands.info(&arguments)
		case "points": try commands.points(&arguments)
		case "enable": try commands.elect(.use, &arguments)
		case "disable": try commands.elect(.ignore, &arguments)
		case "reset": try commands.elect(.automatic, &arguments)
		case "validate": try commands.validate(&arguments)
		case "register": try commands.register(&arguments)
		case "unregister": try commands.unregister(&arguments)
		case "clean": try commands.clean(&arguments)
		case "help": print(Help.text)
		case let other: throw UsageError("Unknown command: \(other)")
		}
	}

	private static func fail(_ message: String, status: Int32) -> Never {
		FileHandle.standardError.write(Data("kitgrip: \(message.shown(keepingLines: true))\n".utf8))
		exit(status)
	}
}

enum Help {
	static let text = """
		kitgrip — manage macOS plug-ins, starting with Final Cut Pro and Motion

		LOOK
		  list [SEARCH]          Final Cut Pro and Motion plug-ins
		    --all                every kind of plug-in, except those in macOS
		    --system             every kind, including those in macOS
		    --point NAME         one kind, such as FxPlug (see: points)
		    --attention          only plug-ins with stale or temporary copies
		    --json               machine-readable output
		  info PLUGIN            every copy of a plug-in and where it lives
		  points                 the kinds of plug-ins on this Mac

		CHOOSE WHAT LOADS
		  enable PLUGIN...       always load the plug-in
		  disable PLUGIN...      never load the plug-in
		    --force              even if Apple makes it
		  reset PLUGIN...        let macOS decide

		DEVELOP
		  validate PATH...       check the plug-ins in an app, or one plug-in bundle
		  register PATH...       validate them, then add them
		  unregister PATH...     remove a registration; the files stay on disk
		    --force              even if you set it to Use, or Apple makes it
		  clean                  show stale copies: missing, in the Trash, or left-over builds
		    --yes                unregister them

		PLUGIN is a bundle identifier, a plug-in name, or its app's name.
		Restart Final Cut Pro or Motion to see a change.

		EXIT STATUS
		  0 success   1 the action failed   2 the command was not understood
		"""
}
