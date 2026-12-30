# Knots

**Notes, checklists and Kanban boards saved as Markdown files on iPhone, iPad and Mac.**

Choose a folder and start writing. Keep it on your device for offline use, or open the same iCloud Drive folder on each device to sync. Knots edits your files in place. You can open them in any text editor.

[Website](https://knots.paluv.de/) · [User guide](docs/Guide.md) · [Roadmap](#roadmap) · [Build](#build) · [Privacy](https://knots.paluv.de/privacy/) · [Support](https://knots.paluv.de/support/)

![A trip to Lisbon organized into To do, Doing and Done columns in Knots on Mac](docs/preview/Mac.png)

## Try it in a minute

1. Open Knots and choose **Select folder or iCloud Drive**. Start with an empty folder. Each folder you link becomes a group.
2. Create a list called **Weekend trip**. Add a few tasks, then check one off.
3. Choose **Copy as board**. The completed task lands in **Done**. Use the arrows on another card to move it to **Doing**. Your original list stays separate.
4. Open the folder in Files or Finder. The checklist and board are saved as [Markdown](docs/Guide.md#file-format) with the suffixes `.list.md` and `.board.md`.

## Inside Knots

<p>
  <img src="docs/preview/tools.png" width="30%" alt="Formatting and insertion tools in an iPhone note">
  <img src="docs/preview/plot.png" width="30%" alt="A bar chart linked to a table in the same note">
  <img src="docs/preview/board.png" width="30%" alt="The Lisbon board with a column picker on iPhone">
</p>

- **Write** with headings, bold text and syntax-highlighted code. Add a table, let formulas fill down as you add rows and chart the results.
- **Organize** by dragging documents into order or moving them between groups. Hide completed items on one list or board without changing the others.
- **Capture** a thought with [on-device dictation in your language](docs/Guide.md#voice-notes) or Siri, or add a task through one of seven built-in [Shortcuts actions](docs/Guide.md#siri-and-shortcuts).
- **Recover** a deleted document from [Trash](docs/Guide.md#trash) or undo recent edits.

## Privacy and optional AI

Knots needs no account, subscription or developer server. The app has no analytics SDK or tracking pixels.

The [writing assistant](docs/Guide.md#writing-assistant) offers Apple Intelligence, optional offline Qwen on compatible Apple silicon devices and Sushi on Mac. Qwen needs a one-time 877 MB download per device. It receives the open document and your request. You decide whether to apply the edit.

[Local MCP on Mac](docs/Guide.md#local-mcp-on-mac) is off by default. Enabling it gives local clients running as you direct read, write and delete access to **all linked folders**. A connected agent may send content to its own provider.

## Roadmap

The next priority is making it faster to capture a thought or check off a task on iPhone. These are proposals, and the order may change.

| Priority | What we want to make possible |
| --- | --- |
| Next · Quick capture | Start a note from the Lock Screen, tick off tasks in a Home Screen widget, pin favorite documents and save links from the share sheet. |
| Then · Find and organize | Search across groups, reorder tasks and columns, and reuse templates for recurring lists and notes. |
| Later · Reminders | Set due dates, repeat tasks and receive local notifications. |
| Exploring · Files and privacy | Keep attachments alongside Markdown, recover earlier versions and protect access to selected groups with Face ID or Touch ID. |

[Suggest a feature or report a bug](https://github.com/davidfesteban/knots/issues). Tell us what you were trying to do and which device you used. Please leave private notes out of public issues.

## Build

Install Xcode’s Metal Toolchain with `xcodebuild -downloadComponent MetalToolchain`. Open `Knots.xcodeproj` in Xcode and run the **Knots** scheme on My Mac or an iPhone simulator. You can also use the [iPhone preview launcher](scripts/iphone-preview.command). Knots supports macOS 14 and iOS/iPadOS 17 or later.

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

[Third-party notices](Knots/Notices.txt) cover the bundled libraries and optional model.
