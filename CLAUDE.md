# CLAUDE.md

## Data rule

- Do not open, read, modify, save over, or close-with-saving a spreadsheet the owner wrote, and never launch Numbers or send it an Apple event while testing.
- Tests run against fakes: in-memory doubles, fixtures, data invented for the test.
- Debugging against live data is the owner's call: ask in chat as an explicit choice, saying exactly what will run, which live data it touches, and what it creates, changes or deletes. A yes covers that run only.
- Take the gentlest route: read without writing; else make a disposable document with `numbers_create_document` and discard it in the same session; else ask the owner for a throwaway one.
- Numbers autosaves a new document into `~/Library/Mobile Documents/com~apple~Numbers/Documents/` within seconds, and closing it without saving leaves that file. After any disposable document, find the `Untitled*.numbers` file it made and move it to the Trash.

## What this is

- A server for the Numbers app through Apple events, sent with `NSAppleEventDescriptor` and `AECreateDesc`; there is no Scripting Bridge and no Objective-C.
- The App Store lists the app as "Numbers Creator Studio"; its bundle identifier is `com.apple.Numbers`. The two names are one app.
- `Package.swift` lists no dependency, and `VersionTests` fails if one is added.
- stdout is the JSON-RPC stream: never `print`.

## Code map

- `NumbersDictionary.swift` holds every code from `Numbers.sdef`; a handler never writes a four-character code. `SdefTests` reads `Numbers.sdef` from the installed app and fails when a code differs, when a property of a class the server drives is neither exposed nor named as left out, or when a record has a field no tool sets; it is skipped where Numbers is missing.
- `NumbersTools` (`Dispatch.swift`, `Tools*.swift`) validates arguments, bounds size and time, checks paths and files, and answers a `Reply`: text and the `TouchedObject`s the log records. `NumbersStore` is the seam: `EventNumbersStore` sends the events, `FakeNumbersStore` stands in for it in the tool tests and `FakeNumbersConnection` in `EventStoreTests`.
- A store operation answers a `StoreResult`, built by `EventNumbersStore.done` from a `Place`: the document, and the sheet and the table when the operation has them, each with its name. `done` adds `document`, `sheet` and `table` to the result and notes the place in the request's `Trace`, so a failure carries the objects that were resolved before it (`StoreFailure`).
- `expected_name` reaches the store as `expectedDocumentName`, `expectedSheetName` or `expectedTableName` (the last two only for deleting a sheet or a table). `document(_:)`, `sheetOf(_:)` and `tableOf(_:)` read the present name and refuse a mismatch before any event that changes anything; a document is found by its `id` specifier, a sheet and a table by position.
- `NumbersTools.run` checks the schema's required arguments and `confirm` before it asks whether Numbers is running. `confirm` is acknowledged in words taken from the schema (`ToolCatalog.acknowledgement`).
- `NumbersTools.failure` drops every error text Numbers gives when the call carries a `password`, because Numbers can echo what it was given.
- `FileInspector` is the only file access: `stat`, `lstat` and `listxattr`, and `removexattr` for the draft mark of a copy saved in a chosen folder. It never opens, reads or writes a file's content. A path Numbers may use is decided by `ChosenFolders`, before any event.
- `FinderAlias.swift` follows Finder aliases in `Arguments.path`, before the folder check: an original outside the chosen folders counts as unreadable, and a new file's own name is never followed.
- Unread file attributes are reported as `Not verified`, never guessed.

## Recorded about Numbers' behaviour

- A document's `id` can change after a save.
- `make` needs the event's subject attribute (`subj`) set to the container, the application as a null descriptor included, and no `insh`: without it Numbers answers -1700. Every creation counts before and after, because Numbers can answer without an error and make nothing. An image is made from the property `file`; `file name` makes none. A new document is the one the `make` reply names, because Numbers may reopen another document at the same moment.
- A row of cells is read with one event per property (`every cell of range "A1:D1"`), which keeps empty cells in place; a count that does not match the width is an error. A formula typed as text starting with `=` is compared with the cell's `formula`.
- iWork applies the zone's offset of now to every cell date (measured in December 2026 with a time zone in winter time and one in summer time, and in Pages 16.0); `CellClock` compensates both ways. A boolean is stored as 1 or 0. Colors are converted between color profiles, within `colorProfileTolerance` per channel.
- `save` with `in` is a save-as even for the document's own path, so a save in place carries the document only, and `save` with `in` takes no `as`. A copy of a draft inherits the attribute `com.apple.document.draft`, and a bare `save` of a draft opens the save panel; the server removes the attribute from a copy saved in a chosen folder and refuses a bare save of a marked file it could not clear. A save to a new path, and an `export` to an extension the format does not take, can write nothing and report success; both tools check the destination before and after.
- A new document is renamed by Numbers within seconds, so `expected_name` ignores a trailing `.numbers` and the mismatch error gives the present name.
- `open` takes no password, so a protected file blocks on Numbers' own dialog; every event is bounded by `Configuration.eventTimeout` and `open` waits `Configuration.openWait`.
- Numbers shares Pages' scripting framework. Measured in Pages 16.0 and not in Numbers: a `sort` of every row kept one header row in place.

## Native surface not used

- Chart data and type, a shape's fill, cell borders, conditional formatting, comments, filter rules, categories, pivot tables, and creating movies, audio clips and groups: absent from the dictionary.
- `duplicate` and `move`: declared by the Standard Suite, not verified for any iWork class.

## Sandbox

- Measured on the real Pages (macOS 27.3), not on Numbers: with no file entitlement, `save` to a path answered -10000 and `export` error 6, no file appeared, nothing was asked, and the app was left with a modal alert, "The document could not be autosaved. Your most recent changes might be lost.", with an OK button. With the former access to `/` the same calls worked. The app can use only a path whose access this server can pass on.
- The entitlements are the App Sandbox, Apple events to `com.apple.Numbers`, the folders the person chooses (`files.user-selected.read-write` and `files.bookmarks.app-scope`) and the log folder. No code or entitlement names a folder of the person's: `ChosenFolders` opens the panel, keeps the bookmarks and reopens them.
- Every path given to a tool must be inside a chosen folder, with links resolved (`requireChosenFolder`), and a destination must also be new. Any other path is refused before an event is sent, so Numbers is never left with the alert.
- A save in the document's own file is not held to the chosen folders. Measured with the sandboxed signature: `stat` and `listxattr` answer outside them too, so the check before and after still works. That Numbers saves such a document in place: not verified.
