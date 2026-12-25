# KitGrip

Manage the plug-ins macOS loads into your apps, starting with Final Cut Pro and Motion.

KitGrip is a Mac app and a command, `kitgrip`. Both sit on top of `pluginkit(8)`, the tool macOS supplies for its plug-in registry. KitGrip gives it plain commands, shows what it hides, and checks that each change took effect.

![The KitGrip window: kinds of plug-ins, the plug-in list, and the details of the selected plug-in](docs/main-window.png)

- See every registered plug-in, where each copy lives, and which copy a host loads.
- Choose whether a plug-in loads: **Use**, **Ignore**, or **Default**, which lets macOS decide.
- Drop an app onto the window to register the plug-ins inside it. KitGrip validates them first and explains any problem.
- Clean up registrations that point to missing files, the Trash, or left-over builds.

KitGrip changes registrations only. It never deletes a file.

| Add plug-ins | Clean up |
| --- | --- |
| ![The Add Plug-ins sheet, with a warning and an error from validation](docs/add-plug-ins.png) | ![The Clean Up sheet, with three stale copies](docs/clean-up.png) |

The pictures show sample plug-ins.

## Requirements

- macOS 14 or later
- Xcode 26 or later to build

## Install

Download the zip from [Releases](https://github.com/belisoful/KitGrip/releases), open it, and move KitGrip to your Applications folder.

The app has an ad hoc signature and is not notarized, so macOS blocks it the first time. Try to open it once, then go to System Settings > Privacy & Security and click Open Anyway. If you would rather not, build it yourself.

## Build

Open `KitGrip.xcodeproj` and run the `KitGrip` scheme. The app contains the command at `KitGrip.app/Contents/Helpers/kitgrip`.

To build only the command:

```bash
swift build --package-path Core -c release
```

The result is `Core/.build/release/kitgrip`. Copy it to a folder on your `PATH`.

`Scripts/release.sh` makes the release zip. To sign a copy for your own Macs with your own certificate, name it; the script then makes no zip:

```bash
IDENTITY="Apple Development" Scripts/release.sh
```

## The command

```text
kitgrip list                      Final Cut Pro and Motion plug-ins
kitgrip list --all                every kind of plug-in, except those in macOS
kitgrip list --attention          plug-ins with stale or temporary copies
kitgrip info "mOSC 2"             every copy of a plug-in and where it lives
kitgrip disable com.example.Glow  never load a plug-in
kitgrip enable com.example.Glow   always load it
kitgrip reset com.example.Glow    let macOS decide
kitgrip validate Glow.app         check the plug-ins in an app
kitgrip register Glow.app         validate them, then add them
kitgrip unregister Glow.app       remove their registrations
kitgrip clean                     show stale copies; add --yes to unregister them
```

`kitgrip help` lists everything. Name a plug-in by its bundle identifier, its name, or its app's name. Add `--json` to `list` for scripts.

Restart Final Cut Pro or Motion to see a change.

## What `pluginkit` does not tell you

- With `-A` or `-D`, which list every version and copy, `pluginkit -m` leaves out FxPlug plug-ins unless the platforms are named. KitGrip names them.
- `pluginkit` exits with status 0 when macOS rejects a plug-in or nothing matched. KitGrip reads the registry back and reports a failure, with the reason from the system log when there is one.
- macOS rejects a plug-in whose containing app it has not seen. KitGrip registers the app first.
- An election belongs to a bundle identifier, so Use and Ignore apply to every copy of a plug-in.
- macOS rediscovers plug-ins. One that you unregister can return while its app is on disk; Ignore is the lasting way to keep it from loading.
- macOS cannot unregister a plug-in whose path has an accented letter, such as `Vidéo`. Ignore works there too.

## Validation

A plug-in must have a readable Info.plist, a bundle identifier, a declared kind, an executable that runs on this Mac, a valid code signature, a system version this Mac meets, and an app around it. Extensions other than FxPlug bundles must also use the App Sandbox. KitGrip warns about plug-ins in temporary folders, Intel-only plug-ins, plug-ins with another registered copy, and kinds of plug-in it does not know. macOS can still refuse a plug-in that passes; KitGrip then says so.

## Source

| Folder | Contents |
| --- | --- |
| `App` | The SwiftUI app |
| `Core/Sources/KitGripCore` | The registry, validation, and models |
| `Core/Sources/KitGripCommand` | The `kitgrip` command |
| `Core/Tests` | Tests, which run against a stand-in for `pluginkit` |
| `Scripts/make-icon.swift` | Draws the app icon |
| `Scripts/release.sh` | Builds the release zip |

```bash
swift test --package-path Core
```

## License

[BSD Zero Clause License](LICENSE) (0BSD). Use the code for anything, with no conditions and no attribution.
