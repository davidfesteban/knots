# Knots

A native notebook for iPhone, iPad and Mac. Write Markdown, tick off a list or move cards across a board. Each group lives in a folder you choose. Work offline or sync files with iCloud Drive. No Knots account or subscription.

**Source available for private, personal, non-commercial use only.** Read the [license](LICENSE) before using the app.

![Knots on Mac showing a Kanban board in the Black theme](docs/preview/Mac.png)

<p>
  <img src="docs/preview/groups.png" width="240" alt="iPhone showing two folder groups and four documents">
  <img src="docs/preview/board.png" width="240" alt="iPhone showing the To do column of a board">
</p>

## Build

Open `Knots.xcodeproj` in Xcode and run the Knots scheme on My Mac or an iPhone simulator. Alternatively, double-click [the simulator launcher](scripts/iphone-preview.command) on a Mac with Xcode and an installed iOS runtime. A physical phone needs a signing team and a unique bundle identifier. Put any personal build overrides in the ignored `Local.xcconfig`. Knots targets macOS 14 and iOS 17 or later. Development Mac builds run outside the App Sandbox. For the sandboxed Mac distribution configuration, add `-xcconfig Store.xcconfig` to xcodebuild. Verify folder permissions, relaunch and agent access on a signed build before distribution.

Knots starts in Black and remembers any theme you choose. Name your default local space and press **Select folder or iCloud Drive** to pick a dedicated folder in Files or Finder. To share notes through iCloud Drive, choose the same folder on each device. Keep it downloaded. Existing Markdown opens in place, so start with a copy when trying the app.

The four optional examples are ordinary files you can edit. **Settings → Groups → Add missing example notes to this folder** restores missing examples without overwriting existing files or bringing back items in Trash.

## Work with your notes

- **Note** opens a Markdown editor. Search matches titles and body text.
- **List** lets you type a title, press Return, and keep adding items with Return. Tap circles to complete items. **Copy as board** creates an independent board and puts completed items under Done.
- **Board** starts with To do, Doing and Done. Tap a column label on iPhone or swipe. Tap Add card and press Return. Move a card from its arrows menu or drag it to a visible column. Tap its text to edit. The column menu renames or removes empty columns.
- On Mac use ⌘N, ⌘L and ⌘B to create notes, lists and boards. Refresh to see changes from another editor. A small dot beside Undo indicates a pending save. A conflict lets you keep the draft as a copy.
- **Undo** restores recent edits to this document, including formatting, inserted blocks and applied AI edits. Typing is grouped into short bursts. Up to 40 edits are kept in memory across the current group, cleared when you switch groups or quit.

## Write and insert blocks

The three buttons at the bottom right of a note work offline. Select text and use **B** for bold, or use **Aa** to switch a paragraph between Heading, Subheading and Body. Heading and bold markup stays in the file while the editor displays styled text. Changes save automatically after a short pause.

<p>
  <img src="docs/preview/tools.png" width="224" alt="Formatting and insertion tools in a note">
  <img src="docs/preview/plot.png" width="224" alt="Chart linked to an editable table">
  <img src="docs/preview/visuals.png" width="224" alt="Highlighted Swift code">
</p>

Press **+** and choose a block to insert at the cursor.

- **Table** supports up to 26 columns and 200 data rows. Rename headers and type values directly. Use references such as `=B1/12`, arithmetic with parentheses, or ranges such as `=SUM(B1:B3)`. AVG, AVERAGE, MIN and MAX also accept ranges. Leave the cell to see the result. Select it to edit the formula. Invalid expressions, cycles and division by zero show `#ERR`.
- **Chart** plots a column of numbers against labels from the first column. Select a table from the same note, a value column and either bars or a line. Edits recalculate the chart.
- **Code** adds a fenced block with basic highlighting for Swift, Python, JavaScript, JSON, SQL and Bash. Code is never run.
- Existing diagrams from version 0.4 appear as read-only steps. Their original Markdown remains intact.

Knots stores block IDs in HTML comments in the Markdown file. Tables use pipe syntax. Chart links use a `knots-chart` fence. Leave the surrounding comments and spacing in place in other editors. Unrecognized formats open as plain text.

## Groups and appearance

Use **Groups → Add** and choose a different folder on this device or iCloud Drive. The house marks the default local space that opens on launch. A checkmark shows where new documents will be saved. All your groups stay in the sidebar. Group names, folder bookmarks and themes are local to each device. Choose Black, White, Water or Retro 98 in Settings.

Retro 98 replaces Beige. Existing Beige selections move to Retro 98 on launch. It uses teal window surrounds, navy title bars and beveled controls. The default stays Black.

![Retro 98 board on Mac](docs/preview/Retro98.png)

Use **…** beside any group to rename it, change the default local space or remove the group.

- **Disconnect group** removes the connection on this device and leaves documents intact.
- **Delete group and contents** requires reviewing document counts and typing the group name. It permanently removes documents including Trash from the underlying storage, affecting other devices. Folder deletion checks filenames and revisions and leaves the directory itself intact. Unrecognized Markdown blocks folder deletion. Folder deletes run file by file, so an interruption can leave a partial deletion. Keep a backup.

## Trash

Swipe left on an iPhone document, right-click a Mac document, use ⌘⌫ on Mac or select Move to Trash from the editor menu. Undo is available for eight seconds. Open the trash icon next to the group name to restore items later. A folder group moves files into its own `Knots Trash/` directory, created on demand. Trash is retained until manually managed. Restore never replaces an existing file.

### File format

Only ordinary, top-level UTF-8 Markdown files are scanned. No index or metadata files are created in your folder. Newly created filenames include the type, UTC creation time and a random suffix. Changing the first heading changes the displayed title. You can rename a file with Knots closed if you preserve its suffix.

| Suffix | Body after a level-one heading and a blank line |
| --- | --- |
| `.md` | Plain Markdown text |
| `.list.md` | One `- [ ] item` or `- [x] item` per line |
| `.board.md` | Each column starts with `## Name` followed by one `- Card` per line. Separate columns with a blank line. |

Visual lists and boards use single-line items and LF endings, including a final newline. Other formats remain editable as plain text. File writes use coordination and a content hash. Other editors may skip file coordination. Make independent backups of important work.

## Writing assistant

Choose **Edit with AI** from the document menu. On compatible devices with Apple Intelligence enabled, use the on-device model on macOS 26 or iOS 26 and later. On Mac you can also run Sushi at `http://127.0.0.1:12345/v1`. The chosen model receives the entire open document and your request. Review the proposed Markdown and apply or discard it.

## Local MCP on Mac

1. Put Knots in its permanent location and link the folders you want to use.
2. Open **Settings → Local MCP**, enable the switch and choose **Copy agent instructions**.
3. Paste into a trusted agent on the same Mac. Restart the client if needed and ask it to list groups. Copy the instructions again if you move the app.

The agent runs the app executable with `--mcp` over standard input and output. There is no network listener, token or iPhone server. The Mac switch is off by default. While enabled, any process running as you can access **every linked folder**, including future groups, even with the window closed. External agents may send documents to their model providers. Agent edits bypass the in-app review screen. Turning the switch off blocks further requests.

Start with `list_groups`, then `list_documents` with a group ID and optional search query. Use `read_document` for current Markdown and revision. Use `create_document` for a new note, list or board. Supply the revision to `update_document`, `delete_document` and `restore_document`. Delete moves the file to Knots Trash. List or read with `trash: true` to recover an item. Refresh the group to see changes immediately. Knots checks for changes when active and preserves unsaved drafts on conflicts.

## Verification

Run `Tests/smoke.sh` with Xcode and Node.js. For the packaged MCP check, install the test-only SDK and pass a Debug Mac bundle. The test re-signs a temporary copy with a unique ID and creates two disposable folders.

```sh
npm ci --prefix Tests --ignore-scripts
xcodebuild -project Knots.xcodeproj -scheme Knots -configuration Debug -destination 'platform=macOS' -derivedDataPath .build/qa CODE_SIGN_IDENTITY=- build
Tests/smoke.sh .build/qa/Build/Products/Debug/Knots.app
```

[Privacy](https://knots.paluv.de/privacy/) · [Support](https://knots.paluv.de/support/)
