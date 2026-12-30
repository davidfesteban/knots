# Using Knots

Choose **Select folder or iCloud Drive**. Use a dedicated folder. Knots edits existing Markdown in place, so try a copy first. To sync, select the same iCloud Drive folder on each device and keep it downloaded for offline use.

[Writing](#writing) · [Groups](#groups) · [Trash](#trash) · [File format](#file-format) · [Siri and Shortcuts](#siri-and-shortcuts) · [Writing assistant](#writing-assistant) · [Local MCP](#local-mcp-on-mac)

## Notes, lists and boards

| Create | Mac shortcut | Try this |
| --- | --- | --- |
| Note | ⌘N | Start typing. Search the group by title or body text. |
| List | ⌘L | Press Return to add each item. Tap a circle to complete it. Choose **Hide done** to the left of **Copy as board** at any time, even before you check the first item. **Copy as board** creates an independent board with completed items in Done. |
| Board | ⌘B | Swipe between columns on iPhone. Use the arrows menu to move a card or drag it to a visible column. Tap its text to edit. Rename or remove empty columns from the column menu. **Hide done** beside **+ Column** hides cards in columns named Done. The column remains a drop target. |

<p>
  <img src="preview/groups.png" width="216" alt="Two folder groups on iPhone">
  <img src="preview/board.png" width="216" alt="The To do column of a board on iPhone">
</p>

Knots saves after a short pause. A dot beside Undo indicates a pending save. If another editor changed the file, save your draft as a copy before refreshing.

**Undo** reverses changes to the current document, including formatting and applied AI edits. Short bursts of typing count as one edit. Knots keeps the most recent 40 edits across the current group in memory until you switch groups or quit.

### Voice notes

Tap the microphone above the document list. Choose a language beside the globe. Knots remembers it on this device. The menu shows languages available for on-device recognition. If **Download language** appears, tap it once to prepare that language.

Tap **Record**, grant access when prompted and speak. Tap **Stop recording**, review the text and choose **Save**. Knots saves only the transcript. A blank transcript creates no note. On Mac, check **System Settings → Sound → Input** if Knots cannot hear you.

## Writing

Use **Aa** to choose Heading, Subheading or Body. Select text and tap **B** for bold. The editor displays the formatting and keeps the Markdown in the file.

<p>
  <img src="preview/tools.png" width="216" alt="The formatting controls">
  <img src="preview/plot.png" width="216" alt="A chart linked to a table">
  <img src="preview/visuals.png" width="216" alt="A highlighted Swift code block">
</p>

Tap **+** to insert a block at the cursor.

- **Table** supports 26 columns and 200 rows. Put labels in A and annual costs in B. Enter `=B1/12` in C1 and tap **+ Row** to carry the calculation into the next row. Tap a result to edit its formula. Invalid expressions, circular references and division by zero show `#ERR`.
- **Formula** adds a total, average, minimum, maximum or count for numeric columns. Blank cells are skipped. New rows appear above the summary and extend its range. Choose **Remove summary** to remove that row. You can also type formulas like `=SUM(B1:B3)` directly.
- **Chart** uses the first column of a table in this note for labels. Choose a numeric column and a bar or line chart. Table edits update the chart. The summary row stays out of the chart.
- **Code** highlights Swift, Python, JavaScript, JSON, SQL and Bash without executing anything.

A new blank note, list or board stays out of the document list until you add content. Leaving a blank draft creates no file. An intentional title, text, item, card or custom board layout counts as content. Existing files are never removed just because they look empty.

## Groups

Choose **Groups → Add** to link a different folder. The house marks the group that opens on launch. The checkmark shows where new documents go. Use **…** beside a group to change the default. Each group follows its folder name. Rename the folder in Files or Finder and refresh Knots. Old display names are replaced when the folder is accessible.

**Settings → Groups → Add missing example notes to this folder** restores missing examples. It skips existing files and items in Trash.

Bookmarks, themes and the **Hide done** choice for each document are specific to each device. **Show done** restores the full view without changing the Markdown. In Settings choose Black (default), White, Water or Retro 98. Older Beige selections switch to Retro 98 automatically.

<details>
<summary>See Retro 98 on Mac</summary>

![Retro 98 board on Mac](preview/Retro98.png)

</details>

### Sort documents

On iPhone or iPad, hold a document title and drag it to its new position. On Mac, drag the row onto another row. Use **Move up** or **Move down** in the document’s row menu for single steps. A search or kind filter keeps hidden rows in their original positions.

Your first reorder creates one file named `Knots Order.json` beside the Markdown. Keep it with the folder to share the order across devices. New files appear at the top. To reset, open the folder status menu beside Trash and choose **Sort by recent changes**.

### Switch devices with iCloud Drive

After **Saved locally**, iCloud may still be uploading. Tap the status above the documents to see pending filenames or errors. Before switching devices, wait for **Uploaded to iCloud**. This confirms the visible group’s files were reported as uploaded. Your other device may still need time to download them. Open the same group there. Knots checks when it returns to the foreground and fetches pending files while the rest stay available. Pull down to refresh on iPhone or tap the refresh arrow.

If another device edited the same document, use **Save draft as a copy** and compare the two files. Uploads and downloads depend on Apple’s iCloud Drive service. Check the folder in Files or Finder if the status stays pending.

### Move between groups

Open the **…** menu of a note, list or board and choose **Cut to move**. Switch groups and choose **Paste here** above the documents. The file stays in its original folder until the move succeeds. Tap **×** to cancel. If someone edited the file in the meantime, review the latest version and cut it again.

You can also drag the icon beside a note, list or board onto another group. On Mac, you can drag the entire row. Or use **Move to Group** in the document menu or the editor’s **…** menu. Knots saves pending edits and moves the original file. If the destination already has that filename, both files stay in place. Moving out of a synced folder can also remove the original on other devices.

### Import and export

Use Files or Finder to copy Markdown files into or out of a linked folder. Keep the filenames and suffixes below to preserve lists and boards. To open an existing folder in place, add it as a group. **Share Markdown** sends the current document’s text.

## Trash

Swipe left on iPhone, right-click or press ⌘⌫ on Mac, or choose **Move to Trash** from the editor menu. Undo is available for eight seconds. Later, open the trash icon by the group name to restore a file. Items stay in `Knots Trash/` until manually removed. Restore never replaces an existing file.

### Removing a group

**Disconnect group** removes the link on this device and keeps every file.

**Delete group and contents** permanently erases the group's documents and Trash, including synced copies. Back up first. Review the counts and type the group name to confirm. Knots checks filenames and revisions and refuses deletion when it finds unrecognized Markdown. Deletion runs file by file, so an interruption can leave a partial deletion. The folder itself remains.

## File format

Knots reads top-level UTF-8 Markdown files and creates no separate index. New filenames include a UTC timestamp and a random suffix. Edit the first heading to change the title. To rename a file, close Knots and preserve the suffix.

| Suffix | Body after a level-one heading and a blank line |
| --- | --- |
| `.md` | Markdown text |
| `.list.md` | One `- [ ] item` or `- [x] item` per line |
| `.board.md` | A `## Name` heading followed by `- Card` lines per column. Separate columns with a blank line. |

Visual lists and boards require single-line entries and LF endings, including a final newline. Other formats open as plain text. Tables use pipe syntax. Charts use a `knots-chart` fence. Keep block IDs in HTML comments and preserve surrounding whitespace. Legacy diagrams remain readable and retain their original Markdown.

Knots coordinates writes and checks content revisions. Other editors may skip coordination. Keep independent backups.

## Siri and Shortcuts

Open Knots and link a folder on this device. The seven actions come with the app. In **Settings → Siri & Shortcuts**, tap **Knots shortcuts** on iPhone or iPad. On Mac, open Shortcuts and look for Knots under App Shortcuts. Try “Create a note in Knots” or “Add a checklist item in Knots” with Siri.

| Action | How it works |
| --- | --- |
| Create Note | Give the note a title and optional body. Leave Group empty for the default folder. |
| Search Documents | Find documents by group, title or text. Pass a result into another action. |
| Read Document | Return the full Markdown, including the title. |
| Update Document | Review the confirmation before replacing text. Plain text keeps a note’s title. Lists and boards require the original Markdown format. |
| Add Checklist Item | Choose a list and enter an item. |
| Move Card | Enter the exact card text and destination column. Ambiguous names stop the move. |
| Move to Trash | Confirm the document and group. Restore it from the group’s Trash if needed. |

### Optional ChatGPT workflow

On compatible devices, make a personal shortcut in Apple Shortcuts. Start with a sample note.

1. Add **Read Knots Document** and select the note.
2. Add **Use Model** and choose the ChatGPT extension. Include the Read result in your request. Only send text you want to share with the provider.
3. Add **Update Knots Document** for the same note. Use the model output as **New Markdown** and the Read result as **Original Markdown**. This prevents a delayed response overwriting a newer edit.

Knots asks for confirmation before replacing the document. For a full preview, add Quick Look before the update. The seven built-in actions work without ChatGPT.

## Writing assistant

In **Settings → Writing assistant**, choose **Qwen · offline** and download the [4-bit model](https://huggingface.co/mlx-community/Qwen2.5-1.5B-Instruct-4bit) once on each device. Allow 877 MB. The progress bar shows the percentage and size received. Close Settings to keep writing while it downloads. Tap **×** to cancel. Knots verifies the download and stores it outside your notes. It requires compatible Apple silicon and at least 6 GB of memory. Use **Remove model** to reclaim the space. The download contacts Hugging Face. Editing runs locally through MLX and requires no account.

Choose **Edit with AI** in the document menu. Start with a short note and a specific request, such as “Fix the spelling and keep my headings.” Review the entire proposed edit before applying. Qwen can make mistakes and is limited to short documents. If generation hits its limit, Knots discards the incomplete result.

Apple Intelligence requires a compatible device with the feature enabled on macOS, iOS or iPadOS 26 or later. Mac users can also run Sushi at `http://127.0.0.1:12345/v1`. The chosen model receives the entire open document and your request. Review the proposed Markdown and apply or discard it.

## Local MCP on Mac

**Enabling MCP allows any process running as you to read and change every linked folder**, including future groups, even with the window closed. Agent edits bypass the review screen. An external agent may send documents to its model provider.

1. Put Knots in its permanent location and link your folders.
2. Open **Settings → Local MCP**, enable the switch and choose **Copy agent instructions**.
3. Paste into a trusted agent on the same Mac. Restart the client if needed and ask it to list groups. Copy the instructions again if you move Knots.

The agent runs Knots with `--mcp` over standard input and output. There is no network listener or mobile server. The switch defaults to off. Disabling it blocks subsequent requests.

| Task | Tools |
| --- | --- |
| Find a document | `list_groups`, then `list_documents` with a group ID and optional search query |
| Read or create | `read_document` returns Markdown and its revision. `create_document` adds a note, list or board. |
| Change or recover | Pass the current revision to `update_document`, `delete_document` or `restore_document`. Delete moves the file to Trash. List or read with `trash: true` to recover an item. |

Knots checks for changes while active. Refresh the group to see agent edits immediately.
