<p align="center">
  <img src="Resources/icon.png" width="128" height="128" alt="apple-numbers-mcp icon">
</p>

# apple-numbers-mcp

A local MCP server, written in Swift, that gives [Claude](https://claude.ai) access to the [Numbers](https://www.apple.com/numbers/) app on this Mac: reading and editing documents, sheets, tables, cell ranges and items, and exporting, protecting and printing them, through Apple events.

Numbers has no framework a separate process can use, so this server drives Numbers itself. The app shows as "Numbers Creator Studio" in permission dialogs and System Settings; its bundle identifier, scripting dictionary and everything this server talks to are those of Numbers.

Not affiliated with or endorsed by Apple Inc.

## Tools

Every result says which document, which sheet and which table it acted on, by its name beside its number or id. A tool that closes, saves, prints, deletes, removes, clears, overwrites, merges, sorts or discards content, or that sets or removes a password, takes `expected_name` and does nothing when it differs from the present name: the document's name, or the sheet's or the table's name when it deletes a sheet or a table. Such a tool also needs `confirm=true`; the tools that only read, make something new or change what can be set back (cell formatting, a row's height, a column's width, a sheet's name, a window, unmerging, transposing) do not. Rows and columns are counted from the table's first row and column, header rows and columns included: with one header row, the first row below it is row 2.

| Tool | What it does |
|---|---|
| `numbers_status` | Checks whether Numbers is installed and running and whether macOS lets this server control it, without showing a permission dialog and without sending Numbers an Apple event. |
| `numbers_list_documents` | Lists the documents open in Numbers, through its document elements. A file that is not open is not listed: Numbers has no library. |
| `numbers_get_document` | Reads one open document's properties, its template and its active sheet. |
| `numbers_list_templates` | Lists the templates Numbers offers for new documents, through its template elements. |
| `numbers_create_document` | Makes a new unsaved document in Numbers: from the default template when neither 'documentTemplate' nor 'withData' is given, otherwise from that template or that template file. Numbers names it by itself and may rename it within seconds, so the name in the result may be out of date a few seconds later; an expected_name that no longer matches is refused with the present name. Numbers saves a new document into iCloud Drive by itself within seconds, whether or not it is ever saved through this server, and nothing here can delete that file. |
| `numbers_open_document` | Opens the Numbers file at 'file' as a document in Numbers. A password-protected file makes Numbers show its own prompt, which this server cannot answer; the call waits 45 seconds for someone to answer it. Closing the document with numbers_close_document undoes it. |
| `numbers_save_document` | Saves one open document: in its own file, which it overwrites, or, with 'in', in a new file there, which must be in ~/Downloads, end in .numbers and sit in a folder that exists (this server makes none). With 'in' a document nobody has saved yet moves to the new file and becomes an ordinary document; an ordinary document, and a draft Numbers already autosaved into iCloud Drive, stay where they are and a copy is written there. A file written at 'in' is checked afterwards, and the unsaved-draft mark macOS puts on a copy of a draft is removed so that a later plain save works. Numbers can report a save it did not make, so the file is checked in both cases. If Numbers itself fails to write, it may show an alert ("The document could not be autosaved") that someone has to dismiss. |
| `numbers_close_document` | Closes one open document in Numbers. With saving=yes it saves in place first; with saving=no its unsaved changes are discarded. Closing cannot be undone from here. |
| `numbers_export_document` | Exports one open document to a new file in the format given, with the options given, and checks afterwards that the file landed. The document itself is not changed. CSV with several tables may write a folder: that is not verified. A password is only requested of Numbers: this server does not open the exported file, so that it is protected is not verified. |
| `numbers_set_password` | Sets a password on one open document, so that opening it asks for it, then reads passwordProtected back. With savingInKeychain Numbers also keeps the password in the user's keychain. A password lost cannot be recovered here. |
| `numbers_remove_password` | Removes the password from one open document, which leaves it unprotected, then reads passwordProtected back. |
| `numbers_print_document` | Prints one open document with Numbers' print command. Without printDialog the job goes at once to Numbers' default printer; a print job cannot be recalled from here. |
| `numbers_list_windows` | Lists Numbers' windows, through its window elements. Windows are what is on the user's screen. |
| `numbers_update_window` | Sets the properties given on one of Numbers' windows, then reads them back. This moves what is on the user's screen; setting the old values undoes it. |
| `numbers_list_sheets` | Lists the sheets of one open document, with the number of each kind of element on each. |
| `numbers_create_sheet` | Adds a sheet at the end of a document, optionally named, and checks that the sheet count grew. Deleting the sheet undoes it. |
| `numbers_update_sheet` | Sets a sheet's name and/or makes it the document's active sheet, then reads both back. Renaming it again or activating the other sheet undoes it. |
| `numbers_delete_sheet` | Deletes a sheet with everything on it, then checks that it is gone. The sheets after it move down one number. It cannot be undone from here. |
| `numbers_list_tables` | Lists the tables of one sheet. |
| `numbers_get_table` | Reads one table's properties. It reads no cell. selectionRange is what the person has selected in Numbers at this moment. |
| `numbers_create_table` | Adds a table to a sheet with the properties given, then reads the table back and fails if Numbers made another. Deleting the table undoes it. |
| `numbers_update_table` | Changes a table's name, sizes, filtered, headerRowsFrozen, headerColumnsFrozen, locked, position, width or height, then reads them back. Lowering rowCount or columnCount discards the rows or columns cut off with their cells, and cannot be undone from here. It replaces or discards content, so it needs expected_name (the document's name) and confirm=true. |
| `numbers_delete_table` | Deletes a table with its cells, then checks that it is gone. It cannot be undone from here. |
| `numbers_sort_table` | Sorts the rows of a table by one column, ascending unless told otherwise. Rows are counted from the table's first row, header rows included (headerRowCount of the table says how many there are): with one header row, the first row below it is row 2. With no 'inRows' Numbers is sent no row range and decides which rows move: in Pages, which shares Numbers' scripting framework, one header row stayed in place when every row was sorted, but that was not run against Numbers, and a sort with several header rows or with 'inRows' is not verified in either, so pass 'inRows' starting at the first row below the header rows (with one header row and columns A to C, "A2:C20") to leave the header rows out of the sort. Afterwards, when the sorted column holds numbers, they are read back and checked to be in order. The order the rows had is not kept by this server. It replaces or discards content, so it needs expected_name (the document's name) and confirm=true. |
| `numbers_transpose_table` | Swaps a table's rows and columns, then checks the sizes swapped. Header rows and columns are swapped with the rest. Transposing again undoes it. |
| `numbers_read_range` | Reads a range of one table, 50 rows to a page (at most 200 rows, 2000 cells and 100 columns), one Apple event per row for each property of value, formattedValue and formula; the format properties are read once for the whole range. Reading stops after 60 seconds. Rows are counted from the table's first row, header rows included (headerRowCount of the table says how many there are): with one header row, the first row below it is row 2. |
| `numbers_write_range` | Writes a grid of values starting at the first cell of 'range', or filling it, at most 500 cells, 100 columns and 100000 characters of text, one Apple event per cell, stopping after 60 seconds and saying which cell it stopped before (stoppedAt). A text starting with = is a formula. Numbers reads a text that looks like a number or a date as one, so "00123" becomes the number 123 unless the cell's format is already text; it stores true as 1 and false as 0. Afterwards every cell written is read back and the first 20 that differ are listed, each text cut at 80 characters, with their total. What a cell held is replaced and this server keeps no copy of it. Rows are counted from the table's first row, header rows included (headerRowCount of the table says how many there are): with one header row, the first row below it is row 2. It replaces or discards content, so it needs expected_name (the document's name) and confirm=true. |
| `numbers_format_range` | Sets the formatting properties given on every cell of a range, replacing the earlier formatting, then reads each back. Numbers converts colors between color profiles, so a color may read back changed by up to 2500 of 65535 in a channel: that is accepted, and the color read back is returned. Numbers has no decimals, currency code or menu entries to set. Setting the old values undoes it. |
| `numbers_clear_range` | Clears the contents, formatting and style of every cell of a range, at most 2000 cells; the cells stay in the table. Afterwards every cell is checked to be empty. This server keeps no copy of what was there. It replaces or discards content, so it needs expected_name (the document's name) and confirm=true. |
| `numbers_merge_range` | Merges the cells of a range into one, which drops the contents of all but one of them. Numbers has no property that shows a merge, so success means only that Numbers accepted the event. Unmerging splits the cells again but does not restore what was dropped. It replaces or discards content, so it needs expected_name (the document's name) and confirm=true. |
| `numbers_unmerge_range` | Unmerges every merged cell in a range. Success means only that Numbers accepted the event. Merging them again undoes it. |
| `numbers_create_row` | Adds 'count' rows above or below the row 'row', then checks the row count grew. Rows are counted from the table's first row, header rows included (headerRowCount of the table says how many there are): with one header row, the first row below it is row 2. Removing the rows undoes it. |
| `numbers_create_column` | Adds 'count' columns before or after the column 'column', then checks the column count grew. Columns are counted from the table's first column, header columns included: A is 1, B is 2. Removing the columns undoes it. |
| `numbers_update_row` | Sets the height of rows firstRow to lastRow (at most 100), then reads each back. Rows are counted from the table's first row, header rows included (headerRowCount of the table says how many there are): with one header row, the first row below it is row 2. The old heights are not kept; setting them again undoes it. |
| `numbers_update_column` | Sets the width of columns firstColumn to lastColumn (at most 100), then reads each back. Columns are counted from the table's first column, header columns included: A is 1, B is 2. The old widths are not kept; setting them again undoes it. |
| `numbers_delete_rows` | Removes rows firstRow to lastRow with their cells (at most 100), then checks the row count fell. Rows are counted from the table's first row, header rows included (headerRowCount of the table says how many there are): with one header row, the first row below it is row 2. It cannot be undone from here. |
| `numbers_delete_columns` | Removes columns firstColumn to lastColumn with their cells (at most 100), then checks the column count fell. Columns are counted from the table's first column, header columns included: A is 1, B is 2. It cannot be undone from here. |
| `numbers_list_items` | Lists the shapes, text items, lines, images, charts, groups, movies and audio clips directly on one sheet. Tables are not items here. |
| `numbers_get_item` | Reads every property Numbers' dictionary gives the class of one item. backgroundFillType is read only. |
| `numbers_create_item` | Adds a shape, text item, line, image or chart to a sheet with the properties given, then reads them back. Movies, audio clips, groups and tables cannot be created here. A shape's fill cannot be set, and a chart's data, type and title are not in Numbers' dictionary: none of them can be set or read here. Deleting the item undoes it. |
| `numbers_update_item` | Sets the properties given on one item, then reads them back; a property left out stays as it is. Each class takes only its own: shape and text item position, width, height, locked, rotation, opacity, reflectionShowing, reflectionValue and objectText; line position, width, height, locked, startPoint, endPoint, rotation, reflectionShowing and reflectionValue; image position, width, height, locked, description, fileName, opacity, rotation, reflectionShowing and reflectionValue; movie the same frame plus fileName, movieVolume, opacity, rotation, reflectionShowing, reflectionValue and repetitionMethod; audio clip position, width, height, locked, fileName, clipVolume and repetitionMethod; chart position, width, height and locked; group position, width, height and rotation. A shape's fill cannot be set. This server keeps no copy of the old values. It replaces or discards content, so it needs expected_name (the document's name) and confirm=true. |
| `numbers_delete_item` | Deletes one item from a sheet, then checks it is gone. The later items of its class move down one number. It cannot be undone from here. |

## What it can reach

- Numbers, through Apple events: the first call that needs it makes macOS ask "apple-numbers-mcp wants to control Numbers Creator Studio". If it is missed or denied, enable it under System Settings → Privacy & Security → Automation → apple-numbers-mcp. No permission is asked for at start-up or by `numbers_status`.
- Files: Numbers opens, saves and exports the files itself, in its own sandbox, and can use only a path whose access this server passes on. The server holds read and write access to `~/Downloads` (saving to a new file and exporting there) and read access to `~/Desktop`, `~/Documents` and `~/Code` (opening, template files, image, movie and audio files). It never reads a file's content; it looks at a path before and after (whether something is there, its size, modification time and identity) and removes the unsaved-draft mark from a copy saved in `~/Downloads`. macOS asks for access to Desktop, Documents and Downloads the first time. Any other path is refused before an event is sent.
- Its own log folder, `~/Library/Logs/codes.eneko.mcp/`.
- No network, and no other application.

## Log

Every call is logged, reads included, in `~/Library/Logs/codes.eneko.mcp/apple-numbers-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the tool, its effect and the kind of object, the name and identifier of each object it touched (document, sheet and table names, cut to 60 characters), how many there were, the outcome, the kind of error and the duration. A call that deletes, sends or runs is written once before it acts and once after. A line never holds the text of a cell, a result, a password or the value of any other argument.

## Install

### Requirements

- macOS 27 or later, with Numbers installed
- Swift 6.0+ and Xcode 27.2 to build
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

- Run against the real Numbers 16.0 (macOS 27.3, invented documents), before the file access described above: creating sheets, tables, shapes, charts and images; writing and reading cells with empty cells, formulas, dates of both seasons and plain days; currency format, alignments, font size and background; sort; deleting an item, a table and a sheet; save to a path; save in place; close with saving; open. Also, earlier, with the events sent another way: reading and writing numbers and text, formulas, sort, merge, unmerge, adding and removing rows and columns, transpose, clear, a table's name and sizes, passwords, export to CSV, Excel and PDF, and creating a document.
- Not run with this build: merge, unmerge, clear, transpose, adding and removing rows and columns, passwords, export, print settings, `numbers_update_window`, text items, lines, `withData` of a new document, and whether lowering `rowCount` discards data.
- Not run since the folder entitlements: opening, saving and exporting through the folders above, removing the draft mark in `~/Downloads`, and whether macOS asks this server for access to Desktop, Documents or Downloads when it looks at a path there. Pages, which shares Numbers' scripting framework, failed to save and to export (-10000 on save, error 6 on export, an alert "The document could not be autosaved" left on screen) when its server held no file access, and worked with it; so saving and exporting go to `~/Downloads` only, opening takes the four folders, and any other path is refused before Numbers is asked. That failure was not reproduced in Numbers.
- Sort: it ran against Numbers, and what became of header rows was not recorded. In Pages one header row stayed in place when every row was sorted. `numbers_sort_table` therefore says that header rows are rows like any other and advises passing `inRows` from the first row below them; `inRows` and several header rows are not verified in either app.
- Numbers renames a document nobody has saved by itself; `expected_name` ignores a trailing `.numbers` and the error for a mismatch gives the present name, so the caller can go on.
- A document made here is a draft until it is saved at a path: Numbers keeps it in iCloud Drive and closing it without saving does not remove that file. A document's `id` can change after a save: list the documents again before taking a "no open document has the id" error to mean it was closed.
- Numbers can report a save or an export done while writing nothing. Both tools check that the file landed. A save with `in` is a save-as, and the copy of a draft inherits the unsaved-draft mark that would make Numbers show its own save panel, so the mark is removed from the new file.
- Opening a password-protected file, or saving or closing a never-saved document, can make Numbers show its own dialog and wait for someone at the keyboard. `numbers_open_document` waits 45 seconds.
- Dates: Numbers applies this Mac's offset of today to every date it shows, so a summer date written in winter is shown an hour early. Every cell date is converted on the way in and out. Measured in December 2026 with a time zone in winter time and one in summer time.
- Colors: Numbers converts color profiles. Pure blue, 0, 0, 65535, read back as 7, 114, 65418. A color that reads back within 2500 per channel is accepted and the color read back is returned. A boolean is stored as 1 or 0.
- A new document is the one the `make` reply names, because Numbers may reopen another document at the same moment.
- Reading or writing a range is one Apple event per cell property, so a call is bounded by the number of cells and by a time budget that ends it with a notice saying where to continue.
- A merge has no property that shows it, so `numbers_merge_range` and `numbers_unmerge_range` report only that Numbers accepted the event. A merge across a header and the body is refused by Numbers.
- Not in Numbers' dictionary, so no tool: chart data and type, cell borders, conditional formatting, comments, filter rules, categories, pivot tables, a shape's fill, creating movies, audio clips and groups, and decimals, currency code or menu entries of a cell format.

## Licence

MIT
