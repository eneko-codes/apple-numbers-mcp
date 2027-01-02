<p align="center">
  <img src="Resources/icon.png" width="128" height="128" alt="apple-numbers-mcp icon">
</p>

# apple-numbers-mcp

A local MCP server, written in Swift, that gives [Claude](https://claude.ai) access to the [Numbers](https://www.apple.com/numbers/) app on this Mac: reading and editing documents, sheets, tables, cell ranges and items, and exporting, protecting and printing them, through Apple events.

Numbers has no framework a separate process can use, so this server drives Numbers itself. The app shows as "Numbers Creator Studio" in permission dialogs and System Settings; its bundle identifier, scripting dictionary and everything this server talks to are those of Numbers.

Not affiliated with or endorsed by Apple Inc.

## Tools

Every result says which document, which sheet and which table it acted on, by its name beside its number or id. A tool that closes, saves, prints, deletes, removes, clears, overwrites, merges, sorts or discards content, or that sets or removes a password, takes `expected_name` and does nothing when it differs from the present name: the document's name, or the sheet's or the table's name when it deletes a sheet or a table. Such a tool also needs `confirm=true`; the tools that only read, make something new or change what can be set back (cell formatting, a row's height, a column's width, a table's name or size, a sheet's name, a window, unmerging, transposing) do not. `numbers_update_table` refuses to lower `rowCount` or `columnCount`: `numbers_delete_rows` and `numbers_delete_columns` remove rows and columns. Rows and columns are counted from the table's first row and column, header rows and columns included: with one header row, the first row below it is row 2.

| Tool | What it does |
|---|---|
| `numbers_status` | Checks whether Numbers is installed, running and controllable by this server, and shows the chosen folders. |
| `numbers_choose_folder` | Opens the macOS folder panel, where the person picks the folders this server may use. |
| `numbers_list_documents` | Lists the documents open in Numbers. |
| `numbers_get_document` | Reads the properties, template and active sheet of one open document. |
| `numbers_list_templates` | Lists the templates Numbers offers for new documents. |
| `numbers_create_document` | Creates a new unsaved document in Numbers, from the default template, a template or a template file. |
| `numbers_open_document` | Opens a Numbers file as a document in Numbers. |
| `numbers_save_document` | Saves one open document in its own file, or in a new file in a chosen folder. |
| `numbers_close_document` | Closes one open document in Numbers, saving or discarding its unsaved changes. |
| `numbers_export_document` | Exports one open document to a new file as PDF, Excel, CSV or an older Numbers format. |
| `numbers_set_password` | Sets a password on one open document. |
| `numbers_remove_password` | Removes the password from one open document. |
| `numbers_print_document` | Prints one open document on a printer. |
| `numbers_list_windows` | Lists Numbers' windows, front to back. |
| `numbers_update_window` | Changes the position, size or state of one of Numbers' windows. |
| `numbers_list_sheets` | Lists the sheets of one open document with the count of each kind of element on them. |
| `numbers_create_sheet` | Adds a sheet to the end of a document. |
| `numbers_update_sheet` | Renames a sheet or makes it the document's active sheet. |
| `numbers_delete_sheet` | Deletes a sheet with everything on it. |
| `numbers_list_tables` | Lists the tables of one sheet. |
| `numbers_get_table` | Reads the properties of one table, not its cells. |
| `numbers_create_table` | Adds a table to a sheet. |
| `numbers_update_table` | Changes a table's name, header and footer counts, freezing, lock, position or dimensions. |
| `numbers_delete_table` | Deletes a table with its cells. |
| `numbers_sort_table` | Sorts the rows of a table by one column. |
| `numbers_transpose_table` | Swaps the rows and columns of a table. |
| `numbers_read_range` | Reads the values, formatted values, formulas or formatting of a range of cells in one table. |
| `numbers_write_range` | Writes values or formulas into a range of cells in one table. |
| `numbers_format_range` | Sets the font, format, alignment, colors and wrapping of a range of cells. |
| `numbers_clear_range` | Clears the contents, formatting and style of a range of cells. |
| `numbers_merge_range` | Merges the cells of a range into one. |
| `numbers_unmerge_range` | Unmerges the merged cells in a range. |
| `numbers_create_row` | Adds rows above or below a row of a table. |
| `numbers_create_column` | Adds columns before or after a column of a table. |
| `numbers_update_row` | Sets the height of rows of a table. |
| `numbers_update_column` | Sets the width of columns of a table. |
| `numbers_delete_rows` | Removes rows of a table with their cells. |
| `numbers_delete_columns` | Removes columns of a table with their cells. |
| `numbers_list_items` | Lists the shapes, text items, lines, images, charts, groups, movies and audio clips on one sheet. |
| `numbers_get_item` | Reads the properties of one item on a sheet. |
| `numbers_create_item` | Adds a shape, text item, line, image or chart to a sheet. |
| `numbers_update_item` | Changes the properties of one item on a sheet. |
| `numbers_delete_item` | Deletes one item from a sheet. |

## What it can reach

- Numbers, through Apple events: the first call that needs it makes macOS ask "apple-numbers-mcp wants to control Numbers Creator Studio". If it is missed or denied, enable it under System Settings → Privacy & Security → Automation → apple-numbers-mcp. No permission is asked for at start-up or by `numbers_status`.
- Files: Numbers opens, saves and exports the files itself, in its own sandbox, and can use only a path whose access this server passes on. It reaches only the folders you choose, in the macOS folder panel that `numbers_choose_folder` opens; no folder is written into its code or its entitlements. A chosen folder is open to the server with everything inside it, for reading and for new files, so choose the narrowest one that holds what you need. The choice is kept in the server's own sandbox container as a security-scoped bookmark and holds after a restart. To withdraw every choice, delete `chosen-folders.plist` from `~/Library/Containers/codes.eneko.apple-numbers-mcp/Data/Library/Application Support` and restart Claude. They serve for saving to a new file, exporting, opening, template files, image, movie and audio files. A call for a file outside the chosen folders (links and `..` resolved) is refused before an event is sent, and says to call `numbers_choose_folder`, which opens the panel at that file's folder. A document that Numbers already has open is saved in its own file wherever that is. The server never reads a file's content; it looks at a path before and after (whether something is there, its size, modification time and identity) and removes the unsaved-draft mark from a copy saved in a chosen folder. A Finder alias in a path is followed to its original, which has to be in a chosen folder too, and the result says so; an alias where a new file would go is not followed.
- Its own log folder, `~/Library/Logs/codes.eneko.mcp/`.
- No network, and no other application.

## Log

Every call is logged, reads included, in `~/Library/Logs/codes.eneko.mcp/apple-numbers-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the tool, its effect and the kind of object, the name and identifier of each object it touched (document, sheet and table names, cut to 60 characters), how many there were, the outcome, the kind of error and the duration. A call that deletes, sends or runs is written once before it acts and once after. A line never holds the text of a cell, a result, a password or the value of any other argument.

## Install

### Requirements

- macOS 27.3 or later, with Numbers installed
- Swift 6.0+ and Xcode 27.3 to build
- A code-signing identity of your own, so that the permission survives a rebuild

### Build and install

Releases on GitHub carry the source only, so you build the package yourself. Run `./scripts/pack.sh` from the repository folder. It builds the release binary for Apple silicon, signs it, checks the sandbox and the tools, and writes `dist/apple-numbers-mcp.mcpb`. Set `MCPB_SIGN_IDENTITY` to the name or hash of a signing certificate; without it the binary is signed ad hoc and macOS asks for permission again after every rebuild. The extension's icon is taken from the installed Numbers when the package is built and is not kept in the repository; where Numbers is missing, the drawing in `Resources/icon.png` stands in.

Open `dist/apple-numbers-mcp.mcpb` with Claude Desktop: double-click it, or choose Settings › Extensions › Advanced settings › Install Extension.

### Development

```bash
swift build --build-tests
swift test
```

The tests run against in-memory doubles: no test sends an Apple event or touches a document. `SdefTests` reads `Numbers.sdef` from the installed app and fails when a code in `NumbersDictionary.swift` differs from it; it is skipped on a machine without Numbers.

## Known limits

- Run against the real Numbers 16.0 (macOS 27.3, invented documents): creating sheets, tables, shapes, charts and images; writing and reading cells with empty cells, formulas, dates of both seasons and plain days; currency format, alignments, font size and background; sort; deleting an item, a table and a sheet; save to a path; save in place; close with saving; open. Numbers also carried out these commands when they were sent another way, not by this server's own events: reading and writing numbers and text, formulas, sort, merge, unmerge, adding and removing rows and columns, transpose, clear, a table's name and sizes, passwords, export to CSV, Excel and PDF, and creating a document.
- Not run with this server's own events: merge, unmerge, clear, transpose, adding and removing rows and columns, passwords, export, print settings, `numbers_update_window`, text items, lines, `withData` of a new document.
- Not run with a chosen folder: opening, saving and exporting there, and removing the draft mark there. Pages, which shares Numbers' scripting framework, failed to save and to export (-10000 on save, error 6 on export, an alert "The document could not be autosaved" left on screen) when its server held no file access, and worked with it; so any path outside the chosen folders is refused before Numbers is asked. That failure was not reproduced in Numbers.
- Sort: it ran against Numbers, and what became of header rows was not recorded. In Pages one header row stayed in place when every row was sorted. `numbers_sort_table` therefore answers with a note, when the table has header rows and no `inRows` was given, that advises passing `inRows` from the first row below them; `inRows` and several header rows are not verified in either app.
- Numbers renames a document nobody has saved by itself; `expected_name` ignores a trailing `.numbers` and the error for a mismatch gives the present name, so the caller can go on.
- A document made here is a draft until it is saved at a path: Numbers keeps it in iCloud Drive and closing it without saving does not remove that file. A document's `id` can change after a save: list the documents again before taking a "no open document has the id" error to mean it was closed.
- Numbers can report a save or an export done while writing nothing. Both tools check that the file landed. A save with `in` is a save-as, and the copy of a draft inherits the unsaved-draft mark that would make Numbers show its own save panel, so the mark is removed from the new file.
- Opening a password-protected file, or saving or closing a never-saved document, can make Numbers show its own dialog and wait for someone at the keyboard. `numbers_open_document` waits 45 seconds.
- Dates: Numbers applies this Mac's offset of today to every date it shows, so a summer date written in winter is shown an hour early. Every cell date is converted on the way in and out. Measured in December 2026 with a time zone in winter time and one in summer time.
- Colors: Numbers converts color profiles. Pure blue, 0, 0, 65535, read back as 7, 114, 65418. A color that reads back within 2500 per channel is accepted and the color read back is returned. A boolean is stored as 1 or 0.
- A new document is the one the `make` reply names, because Numbers may reopen another document at the same moment.
- Reading a range is one Apple event per row for each property, and writing one is an Apple event per cell and two more per row to read it back, so a call is bounded by the number of cells and by a time budget that ends it with a notice saying where to continue.
- A merge has no property that shows it, so `numbers_merge_range` and `numbers_unmerge_range` report only that Numbers accepted the event. A merge across a header and the body is refused by Numbers.
- Not in Numbers' dictionary, so no tool: chart data and type, cell borders, conditional formatting, comments, filter rules, categories, pivot tables, a shape's fill, creating movies, audio clips and groups, and decimals, currency code or menu entries of a cell format.

## Licence

MIT
