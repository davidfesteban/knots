# Knots

**Markdown notes, checklists and Kanban boards for Mac, iPhone and iPad.**

Pick a folder and start writing. Keep it on your device or choose the same iCloud Drive folder on each device. Your notes stay readable in any text editor. No Knots account or subscription.

[Website](https://knots.paluv.de/) · [User guide](docs/Guide.md) · [Build](#build) · [Privacy](https://knots.paluv.de/privacy/) · [Support](https://knots.paluv.de/support/)

![A Kanban board in Knots on Mac](docs/preview/Mac.png)

- **Write** with headings, bold text, highlighted code, tables, formulas and linked charts.
- **Plan** with a checklist. Copy it to a board whenever you want to move tasks between columns.
- **Use [Siri and Shortcuts](docs/Guide.md#siri-and-shortcuts)** to capture a note, add a task or move a card. Seven actions come with the app.
- **Edit with AI** on supported Apple devices or use Sushi on Mac. Review each suggestion before applying it.
- **Connect an agent** with [local MCP on Mac](docs/Guide.md#local-mcp-on-mac). This optional setting grants direct access to every linked folder.

## Build

Open `Knots.xcodeproj` in Xcode and run the **Knots** scheme on My Mac or an iPhone simulator. You can also use the [iPhone preview launcher](scripts/iphone-preview.command). Knots supports macOS 14 and iOS/iPadOS 17 or later.

For a physical device, choose a signing team and a unique bundle ID. Keep personal overrides in the ignored `Local.xcconfig`. Mac development builds run outside the sandbox. Use `-xcconfig Store.xcconfig` for sandbox checks.

## Source map

| Folder | Responsibility |
| --- | --- |
| [App](Knots/App) | Create shared services once and pass them to SwiftUI screens. |
| [Documents](Knots/Documents) | Convert between Markdown and document values. Keep transformations independent of the UI and disk. |
| [Library](Knots/Library) | Own group selection, undo and autosave. Isolate bookmarks and coordinated file access. |
| [Editor](Knots/Editor) | Render documents and send edits to the library. |
| [Shortcuts](Knots/Shortcuts) | Resolve linked documents and check edits for Siri and Apple Shortcuts. |
| [Integrations](Knots/Integrations) | Keep reviewed AI suggestions separate from direct Mac agent writes. |

## Verification

Run `Tests/smoke.sh` with Xcode and Node.js. For the full check, including the packaged Mac MCP server, run the following from the repository root.

```sh
npm ci --prefix Tests --ignore-scripts
xcodebuild -project Knots.xcodeproj -scheme Knots -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath .build/qa CODE_SIGN_IDENTITY=- build
Tests/smoke.sh .build/qa/Build/Products/Debug/Knots.app
```

Tests use temporary folders, a local model fixture and a separately signed copy of the app. Before distribution, verify folder access after relaunch, iCloud sync and MCP on signed devices.

## License

Source available for **private, personal, non-commercial use only**. See the [Knots Personal Use License](LICENSE).
