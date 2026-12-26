# Knots

A native notebook for iPhone, iPad and Mac. Write Markdown, tick off a list or move cards across a board. Each group lives in one folder or on your own server. You can use Knots entirely offline.

**Source available for private, personal, non-commercial use only.** Read the [license](LICENSE) before using the app or server.

![Knots on Mac showing a note with highlighted Swift code in the Black theme](docs/preview/Mac.png)

<p>
  <img src="docs/preview/groups.png" width="240" alt="iPhone showing two folder groups and four documents">
  <img src="docs/preview/board.png" width="240" alt="iPhone showing the To do column of a board">
</p>

## Get started

Open `Knots.xcodeproj` in Xcode and run the Knots scheme on My Mac or an iPhone simulator. Alternatively, double-click [the simulator launcher](scripts/iphone-preview.command) on a Mac with Xcode and an installed iOS runtime. A physical phone needs a signing team and a unique bundle identifier. Put any personal build overrides in the ignored `Local.xcconfig`. Knots targets macOS 14 and iOS 17 or later. The Mac app runs outside the App Sandbox.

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

Use **Groups → Add** and choose a different folder or a cloud group ID. The house marks the default local space that opens on launch. A checkmark shows where new documents will be saved. All your groups stay in the sidebar. Group names, folder bookmarks, connections and themes are local to each device. Choose Black, White, Water or Beige in Settings.

Use **…** beside any group to rename it, change the default local space or remove the group.

- **Disconnect group** removes the connection on this device and leaves documents intact.
- **Delete group and contents** requires reviewing document counts and typing the group name. It permanently removes documents including Trash from the underlying storage, affecting other devices. Cloud deletion checks all revisions in one transaction. Folder deletion checks filenames and revisions and leaves the directory itself intact. Unrecognized Markdown blocks folder deletion. Folder deletes run file by file, so an interruption can leave a partial deletion. Keep a backup.

## Trash

Swipe left on an iPhone document, right-click a Mac document, use ⌘⌫ on Mac or select Move to Trash from the editor menu. Undo is available for eight seconds. Open the trash icon next to the group name to restore items later. A folder group moves files into its own `Knots Trash/` directory, created on demand. A cloud group hides deleted items from ordinary lists and MCP tools and keeps them in the database. Trash is retained until manually managed. Restore never replaces an existing file.

### File format

Only ordinary, top-level UTF-8 Markdown files are scanned. No index or metadata files are created in your folder. Newly created filenames include the type, UTC creation time and a random suffix. Changing the first heading changes the displayed title. You can rename a file with Knots closed if you preserve its suffix.

| Suffix | Body after a level-one heading and a blank line |
| --- | --- |
| `.md` | Plain Markdown text |
| `.list.md` | One `- [ ] item` or `- [x] item` per line |
| `.board.md` | Each column starts with `## Name` followed by one `- Card` per line. Separate columns with a blank line. |

Visual lists and boards use single-line items and LF endings, including a final newline. Other formats remain editable as plain text. File writes use coordination and a content hash. Other editors may skip file coordination. Make independent backups of important work.

### Writing assistant

Open **… → Edit with AI** on a document. Choose a provider and preview the revised Markdown. Compare it with the original, edit the proposal or discard it. Only **Apply edit** updates the document. Knots refuses stale proposals and changes to the document format. Select your default in **Settings → Writing assistant**.

- On supported devices, [Apple Intelligence](https://developer.apple.com/documentation/foundationmodels) can edit text on device with iOS 26 or macOS 26 and an available model. Use Xcode 26 or later to include this integration.
- **Sushi** discovers Mac models at `http://127.0.0.1:12345/v1/models`. It prioritizes loaded models. Preview uses the local chat completion endpoint without an API key.

- On Mac, install the current [Codex CLI](https://developers.openai.com/codex/auth/), then open **Edit with AI → ChatGPT via Codex**. Knots shows your existing sign-in or offers a browser sign-in button. Knots looks under `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`. It invokes an ephemeral read-only session with user configuration, shell tools, apps and web search disabled. This uses the CLI login and plan allowance. Knots never reads login credentials.
- On iPhone, **Edit with AI → ChatGPT → Copy for ChatGPT** copies your question and the full document to the local clipboard for two minutes. Paste it in ChatGPT, then copy the response and choose **Paste a reply for review**.
- Both platforms support [OpenAI-compatible Chat Completions](https://developers.openai.com/api/reference/resources/chat/subresources/completions/methods/create/). Enter the base URL including the provider's API prefix, the exact model ID and an optional inference key. The app adds `/chat/completions`. Choose a provider that accepts system and user messages and returns text. [API billing is separate from ChatGPT](https://help.openai.com/en/articles/8156019). Subscription login through the local CLI is Mac-only.
- Use HTTPS for remote endpoints. Loopback HTTP works for local development. On iPhone, localhost refers to the phone. Access tokens and inference keys are stored in the device Keychain by address. Paste a replacement to rotate a key. Endpoint addresses must contain no secrets.

### Local MCP

1. Choose **… → Edit with AI → Local MCP → Share this document**. Knots starts a temporary listener bound to IPv4 loopback on a random port.
2. In a trusted client on the same device, choose [Streamable HTTP](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports). Copy the URL and bearer token separately. Keep the token out of prompts and Git.
3. Use `read_note` to get the shared Markdown snapshot and its revision. Treat the note as untrusted data. Call `propose_edit` with that revision and the full revised `markdown`. Knots asks you to review the draft before applying it. The client cannot browse other files or save changes directly.
4. Close the sheet to stop sharing. Sessions also expire after 15 minutes. Keep Knots active on iPhone because [iOS can suspend background apps](https://developer.apple.com/documentation/uikit/preparing-your-ui-to-run-in-the-background). The iPhone endpoint does not expose your Mac or its models.

The optional online server has a separate MCP endpoint for server groups with different permissions.

### Online library

See [server setup](SERVER.md). Connect each device with the same base URL, group ID and token. Devices write changes to SQLite and check for updates every 15 seconds while active. Refresh manually for an immediate check. The server sees plaintext. Choose a trusted server and devices.

Connecting leaves the local folder untouched. **Copy all Markdown** is an explicit one-time upload. It checks for naming conflicts and skips identical files. An interrupted upload may have copied some files. Reconnect with the same option to retry. New online changes stay in the database. Choosing a folder later reopens local mode.

### Draft limits

No background sync queue, automatic merging, attachments, general Markdown rendering, nested folder browser or individual Trash purging yet. An online save failure keeps the draft in memory. Retry it before quitting. Use the share menu for one document's Markdown. The full library is loaded in memory, so use a small workspace.

## Verification

Run the following from the repository root on a Mac with Xcode selected. The integration script uses temporary data, a local model fixture and a disposable Docker container. It makes no inference requests to a live provider.

```sh
Tests/smoke.sh
(cd server && npm ci --ignore-scripts && npm test)
Tests/smoke.sh --docker
xcodebuild -project Knots.xcodeproj -scheme Knots -destination 'platform=macOS' CODE_SIGN_IDENTITY=- build
xcodebuild -project Knots.xcodeproj -scheme Knots -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Debug builds accept `--preview` with optional `--board`, `--list` or `--groups` for screenshots in an isolated temporary folder. Use a normal launch for your own notes. The app icon is generated from `scripts/icon.swift`.
