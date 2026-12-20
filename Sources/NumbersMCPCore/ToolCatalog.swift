import Foundation

public enum ToolCatalog {

    public static let exportFormats = ["PDF", "Microsoft Excel", "CSV", "Numbers 09"]
    public static let exportExtensions = [
        "PDF": "pdf", "Microsoft Excel": "xlsx", "CSV": "csv", "Numbers 09": "numbers",
    ]
    public static let imageQualities = ["Good", "Better", "Best"]
    public static let formatNames = [
        "automatic", "checkbox", "currency", "date and time", "fraction", "number", "percent",
        "pop up menu", "scientific", "slider", "stepper", "text", "duration", "rating", "numeral system",
    ]
    public static let horizontalAlignments = ["auto align", "center", "justify", "left", "right"]
    public static let verticalAlignments = ["bottom", "center", "top"]
    public static let repetitionMethods = ["none", "loop", "loop back and forth"]
    public static let cellProperties = ["value", "formattedValue", "formula"]
    public static let formatProperties = [
        "fontName", "fontSize", "format", "alignment", "verticalAlignment", "textColor",
        "backgroundColor", "textWrap",
    ]

    static func tool(
        _ name: String, _ title: String, does: String, returns: String, refuses: String? = nil,
        properties: [String: Value] = [:], required: [String] = [], effect: ToolEffect, on kind: String,
        destructive: Bool = false, idempotent: Bool = false, openWorld: Bool = false, unconfirmedBecause: String? = nil
    ) -> Tool {
        var description = does + "\n\nReturns " + returns
        if let refuses { description += "\n\nRefuses " + refuses }
        var schema: [String: Value] = [
            "type": "object", "properties": .object(properties), "additionalProperties": false,
        ]
        if !required.isEmpty { schema["required"] = .array(required.map { .string($0) }) }
        return Tool(
            name: name, title: title, description: description, inputSchema: .object(schema),
            annotations: .init(
                readOnlyHint: effect == .read, destructiveHint: destructive || effect == .delete,
                idempotentHint: idempotent || effect == .read, openWorldHint: openWorld),
            effect: effect, on: kind, unconfirmedBecause: unconfirmedBecause)
    }

    static func string(_ description: String) -> Value {
        ["type": "string", "description": .string(description)]
    }

    static func boolean(_ description: String) -> Value {
        ["type": "boolean", "description": .string(description)]
    }

    static func integer(_ description: String, range: ClosedRange<Int>? = nil, default fallback: Int? = nil) -> Value {
        var schema: [String: Value] = ["type": "integer", "description": .string(description)]
        if let range {
            schema["minimum"] = .int(range.lowerBound)
            schema["maximum"] = .int(range.upperBound)
        }
        if let fallback { schema["default"] = .int(fallback) }
        return .object(schema)
    }

    static func moved(_ range: ClosedRange<Int>) -> String {
        "A value outside \(range.lowerBound)–\(range.upperBound) is moved to the nearest end and the result says so."
    }

    static func number(_ description: String, range: ClosedRange<Double>) -> Value {
        [
            "type": "number", "description": .string(description + " A value outside \(Int(range.lowerBound))–\(Int(range.upperBound)) is moved to the nearest end and the result says so."),
            "minimum": .double(range.lowerBound), "maximum": .double(range.upperBound),
        ]
    }

    static func choice(_ description: String, _ options: [String]) -> Value {
        ["type": "string", "description": .string(description), "enum": .array(options.map { .string($0) })]
    }

    static func list(_ description: String, of values: [String]) -> Value {
        [
            "type": "array", "description": .string(description),
            "items": ["type": "string", "description": "One property name.", "enum": .array(values.map { .string($0) })],
        ]
    }

    static func point(_ description: String) -> Value {
        [
            "type": "object", "description": .string(description + " A coordinate outside \(Configuration.itemCoordinate.lowerBound)–\(Configuration.itemCoordinate.upperBound) is moved to the nearest end and the result says so."),
            "properties": [
                "x": ["type": "integer", "description": "The horizontal coordinate, as Numbers defines it (its dictionary names no unit)."],
                "y": ["type": "integer", "description": "The vertical coordinate, as Numbers defines it (its dictionary names no unit)."],
            ],
            "required": ["x", "y"], "additionalProperties": false,
        ]
    }

    static func color(_ description: String) -> Value {
        let channel: (String) -> Value = { name in
            ["type": "integer", "description": .string("The \(name) channel, a whole number from 0 to 65535."), "minimum": 0, "maximum": 65535]
        }
        return [
            "type": "object",
            "description": .string("\(description) Each channel is a whole number from 0 to 65535, as Numbers' dictionary states: blue is {\"red\": 0, \"green\": 0, \"blue\": 65535}. Numbers converts colors between color profiles, so a color may read back slightly changed."),
            "properties": ["red": channel("red"), "green": channel("green"), "blue": channel("blue")],
            "required": ["red", "green", "blue"], "additionalProperties": false,
        ]
    }

    static func confirm(_ acknowledged: String) -> Value {
        boolean("Must be true. It acknowledges that \(acknowledged). Without it the call is refused and changes nothing.")
    }

    static func acknowledgement(of tool: Tool) -> String {
        let text = tool.inputSchema.objectValue?["properties"]?.objectValue?["confirm"]?.objectValue?["description"]?.stringValue ?? ""
        guard let start = text.range(of: "It acknowledges that "), let end = text.range(of: ". Without it") else {
            return "its effect, as described in the tool's description"
        }
        return String(text[start.upperBound..<end.lowerBound])
    }

    static let documentID = string("Id of an open document: the 'id' field of numbers_list_documents, numbers_create_document or numbers_open_document. Two open documents can have the same name; the id tells them apart.")
    static let expectedName = string("The document's name, copied from the 'name' field of numbers_list_documents, for example \"Budget\". A trailing .numbers is ignored on either side. Numbers renames a document nobody has saved by itself within seconds, so a refusal is not an error of yours: the error gives the present name, and that is the one to use. When the document's present name differs, the call is refused with both names and changes nothing. Letter case and surrounding spaces are ignored.")
    static let expectedSheetName = string("The sheet's name, copied from the 'name' field of numbers_list_sheets, for example \"Sheet 1\". Sheet numbers shift when sheets are added or deleted, so this also catches a number that no longer points at the sheet meant. When the sheet's present name differs, the call is refused with both names and changes nothing. Letter case and surrounding spaces are ignored.")
    static let expectedTableName = string("The table's name, copied from the 'name' field of numbers_list_tables, for example \"Table 1\". Table numbers shift when tables are added or deleted, so this also catches a number that no longer points at the table meant. When the table's present name differs, the call is refused with both names and changes nothing. Letter case and surrounding spaces are ignored.")

    static let sheetNumber = integer("Number of the sheet in the document, from 1, as the 'index' of its row in numbers_list_sheets. Numbers shifts the numbers when a sheet is added or deleted.", range: 1...10_000_000)
    static let tableNumber = integer("Number of the table in its sheet, from 1, as the 'index' of its row in numbers_list_tables. Numbers shifts the numbers when a table is added or deleted.", range: 1...10_000_000)

    static func limit(_ rows: String, _ range: ClosedRange<Int>, _ fallback: Int) -> Value {
        integer("Most \(rows) to return in one page. \(moved(range))", range: range, default: fallback)
    }

    static let offset = integer("Rows to skip before the first one returned. \(moved(Configuration.offsetRange))", range: Configuration.offsetRange, default: 0)

    static let documentAddress: [String: Value] = ["id": documentID]
    static let sheetAddress: [String: Value] = ["id": documentID, "sheet": sheetNumber]
    static let tableAddress: [String: Value] = ["id": documentID, "sheet": sheetNumber, "table": tableNumber]

    static let rowCounting = "Rows are counted from the table's first row, header rows included (headerRowCount of the table says how many there are): with one header row, the first row below it is row 2."
    static let columnCounting = "Columns are counted from the table's first column, header columns included: A is 1, B is 2."
    static let rangeRules = "Columns are letters and rows are numbers, both counted from the table's first column and first row, header rows and columns included (headerRowCount and headerColumnCount of the table say how many there are): with one header row, the first row below it is row 2, so \"A2\" is its first cell."
    static let rangeText = "A cell or range in the table's own notation, such as \"B2\" or \"A1:C9\". \(rangeRules)"

    static func refused(_ range: ClosedRange<Int>) -> String {
        "A number outside \(range.lowerBound)–\(range.upperBound), or past the table, is refused."
    }
    static let contentRule = "It replaces or discards content, so it needs expected_name (the document's name) and confirm=true."
    static let nameRefusal = "an expected_name that differs from the document's present name (the error gives both names)"

    static let documentRowFields = "id, name, modified (true when it has unsaved changes), file (absolute path of its file; absent when it has none) and passwordProtected"
    static let documentRecordFields = "id, name, modified (true when it has unsaved changes), file (absolute path of its file; absent when it has none), passwordProtected, documentTemplate (an object of id and name; absent when unknown), sheetCount, activeSheet (name of the active sheet; absent when unknown) and activeSheetIndex (its number; absent when two sheets share the name)"
    static let sheetFields = "index (from 1), name, and the number of tables, shapes, textItems, lines, images, charts, groups, movies and audioClips on it (null for a count Numbers would not give)"
    static let tableRowFields = "index (from 1), name, rowCount (header and footer rows included), columnCount (header columns included), headerRowCount, headerColumnCount and footerRowCount"
    static let tableRecordFields = "index (from 1), name, rowCount, columnCount, headerRowCount, headerColumnCount, footerRowCount, filtered, headerRowsFrozen, headerColumnsFrozen, locked, position (an object of x and y), width, height, cellRange and selectionRange (coordinates of the whole table and of the selected cells, such as \"A1:C9\")"
    static let documentReference = "document (the id and name of the document acted on)"
    static let sheetReference = "sheet (its number and name)"
    static let tableReference = "table (its number and name)"
    static let placeReference = "\(documentReference), \(sheetReference) and \(tableReference)"
    static let itemFields = "class, index (from 1 among the items of its class on the sheet), position (an object of x and y), width, height and, by class: for a shape or text item locked, rotation, opacity, reflectionShowing, reflectionValue, objectText (plain text) and backgroundFillType (no fill, color fill, gradient fill, advanced gradient fill, image fill or advanced image fill); for a line locked, rotation, reflectionShowing, reflectionValue, startPoint and endPoint; for an image locked, description, file (absolute path of its source, when known), fileName, opacity, rotation, reflectionShowing and reflectionValue; for a movie locked, fileName, movieVolume, opacity, rotation, reflectionShowing, reflectionValue and repetitionMethod (none, loop or loop back and forth); for an audio clip locked, fileName, clipVolume and repetitionMethod; for a chart locked; for a group rotation. A property Numbers does not give is null"

    static let tableProperties: [String: Value] = [
        "name": string("The table's name."),
        "rowCount": integer("Number of rows in the table, header rows and footer rows included. \(moved(Configuration.tableRows))", range: Configuration.tableRows),
        "columnCount": integer("Number of columns in the table, header columns included. \(moved(Configuration.tableColumns))", range: Configuration.tableColumns),
        "headerRowCount": integer("Number of header rows. They are counted in rowCount and in every row number: with 1 header row and rowCount 5, the 4 body rows are rows 2 to 5. \(moved(Configuration.headerOrFooterCount))", range: Configuration.headerOrFooterCount),
        "headerColumnCount": integer("Number of header columns. They are counted in columnCount and in every column number. \(moved(Configuration.headerOrFooterCount))", range: Configuration.headerOrFooterCount),
        "footerRowCount": integer("Number of footer rows. They are counted in rowCount. \(moved(Configuration.headerOrFooterCount))", range: Configuration.headerOrFooterCount),
    ]

    static let itemProperties: [String: Value] = [
        "position": point("The item's top left corner on the sheet."),
        "width": integer("The item's width, as Numbers defines it (its dictionary names no unit). \(moved(Configuration.itemExtent))", range: Configuration.itemExtent),
        "height": integer("The item's height, as Numbers defines it (its dictionary names no unit). \(moved(Configuration.itemExtent))", range: Configuration.itemExtent),
        "locked": boolean("Whether the item is locked."),
        "rotation": integer("The item's rotation in degrees. \(moved(Configuration.rotation))", range: Configuration.rotation),
        "opacity": integer("The item's opacity in percent. \(moved(Configuration.percentage))", range: Configuration.percentage),
        "reflectionShowing": boolean("Whether the item shows a reflection."),
        "reflectionValue": integer("The item's reflection in percent, from 0 (none) to 100 (full). \(moved(Configuration.percentage))", range: Configuration.percentage),
        "objectText": string("The text inside a shape or text item, replaced exactly as given."),
        "startPoint": point("Where a line starts."),
        "endPoint": point("Where a line ends."),
        "description": string("An image's description, read aloud by VoiceOver."),
        "fileName": string("The file of an image, movie or audio clip: the absolute path of an existing file in ~/Desktop, ~/Documents, ~/Downloads or ~/Code; a leading ~ is the home folder."),
        "movieVolume": integer("A movie's volume, from 0 (none) to 100 (full). \(moved(Configuration.percentage))", range: Configuration.percentage),
        "clipVolume": integer("An audio clip's volume, from 0 (none) to 100 (full). \(moved(Configuration.percentage))", range: Configuration.percentage),
        "repetitionMethod": choice("If or how a movie or audio clip repeats.", repetitionMethods),
    ]

    static func merge(_ parts: [String: Value]...) -> [String: Value] {
        parts.reduce(into: [:]) { result, part in result.merge(part) { first, _ in first } }
    }

    public static func all() -> [Tool] {
        statusTools + documentTools + windowTools + sheetTools + tableTools + cellTools + lineTools + itemTools
    }

    static let statusTools: [Tool] = [
        tool(
            "numbers_status", "Numbers availability",
            does: "Checks whether Numbers is installed and running and whether macOS lets this server control it, without showing a permission dialog and without sending Numbers an Apple event.",
            returns: "an object: availability (ready, notInstalled, notRunning, automationDenied or consentNotGranted, the last meaning macOS has not been asked yet), message (the same in words), binary (absolute path of this server's program) and limits (listRowsPerPage, sheetsPerPage, rangeRowsPerPage, mostCellsPerRead, mostCellsPerWrite, cellTimeBudgetSeconds, longestResultCharacters and callDeadlineSeconds, the sizes this server works to).",
            effect: .read, on: "application")
    ]

    static let documentTools: [Tool] = [
        tool(
            "numbers_list_documents", "List open documents",
            does: "Lists the documents open in Numbers, through its document elements. A file that is not open is not listed: Numbers has no library.",
            returns: "an object: documents, \(Configuration.defaultListLimit) to a page (at most \(Configuration.listLimitRange.upperBound)), sorted by name then id, each an object of: \(documentRowFields).",
            properties: ["limit": limit("documents", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset],
            effect: .read, on: "document"),
        tool(
            "numbers_get_document", "Read one open document",
            does: "Reads one open document's properties, its template and its active sheet.",
            returns: "an object of: \(documentRecordFields).",
            properties: documentAddress, required: ["id"], effect: .read, on: "document"),
        tool(
            "numbers_list_templates", "List templates",
            does: "Lists the templates Numbers offers for new documents, through its template elements.",
            returns: "an object: templates, \(Configuration.defaultListLimit) to a page (at most \(Configuration.listLimitRange.upperBound)), sorted by name then id, each an object of id and name.",
            properties: ["limit": limit("templates", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset],
            effect: .read, on: "template"),
        tool(
            "numbers_create_document", "Create a document",
            does: "Makes a new unsaved document in Numbers: from the default template when neither 'documentTemplate' nor 'withData' is given, otherwise from that template or that template file. Numbers names it by itself and may rename it within seconds, so the name in the result may be out of date a few seconds later; an expected_name that no longer matches is refused with the present name. Numbers saves a new document into iCloud Drive by itself within seconds, whether or not it is ever saved through this server, and nothing here can delete that file.",
            returns: "an object of the new document: \(documentRecordFields); and template (the id and name of the template used) or templateFile (its path) when one was given.",
            refuses: "both 'documentTemplate' and 'withData', a template id Numbers does not list, and a template file where no file is.",
            properties: [
                "documentTemplate": string("Id of a template: the 'id' field of numbers_list_templates."),
                "withData": string("Absolute path of a template file (.nmbtemplate) in ~/Desktop, ~/Documents, ~/Downloads or ~/Code; a leading ~ is the home folder. Numbers reads it. Not together with documentTemplate."),
            ],
            effect: .create, on: "document"),
        tool(
            "numbers_open_document", "Open a document",
            does: "Opens the Numbers file at 'file' as a document in Numbers. A password-protected file makes Numbers show its own prompt, which this server cannot answer; the call waits \(Int(Configuration.openWait.components.seconds)) seconds for someone to answer it. Closing the document with numbers_close_document undoes it.",
            returns: "an object of the opened document: \(documentRecordFields).",
            refuses: "a file where no file is.",
            properties: ["file": string("Absolute path of a Numbers file in ~/Desktop, ~/Documents, ~/Downloads or ~/Code, the only folders this server can pass on to Numbers; a leading ~ is the home folder. Numbers reads it.")],
            required: ["file"], effect: .create, on: "document", idempotent: true),
        tool(
            "numbers_save_document", "Save a document",
            does: "Saves one open document: in its own file, which it overwrites, or, with 'in', in a new file there, which must be in ~/Downloads, end in .numbers and sit in a folder that exists (this server makes none). With 'in' a document nobody has saved yet moves to the new file and becomes an ordinary document; an ordinary document, and a draft Numbers already autosaved into iCloud Drive, stay where they are and a copy is written there. A file written at 'in' is checked afterwards, and the unsaved-draft mark macOS puts on a copy of a draft is removed so that a later plain save works. Numbers can report a save it did not make, so the file is checked in both cases. If Numbers itself fails to write, it may show an alert (\"The document could not be autosaved\") that someone has to dismiss.",
            returns: "an object of the document, its name and file read back from Numbers after saving: \(documentRecordFields); and savedTo (the path) when 'in' is given. The copy's own draft mark, when it could not be removed or read, is said in a notice before the data.",
            refuses: "an existing file at 'in', an 'in' not ending in .numbers or in a folder that does not exist, a document in no file or in a file macOS marks as an unsaved draft when no 'in' is given (Numbers would show its own save panel and wait), and \(nameRefusal).",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "in": string("Absolute path of a new file in ~/Downloads, ending in .numbers, where nothing exists, such as \"~/Downloads/Budget.numbers\"; any other folder is refused before Numbers is asked, because this server can pass Numbers access to ~/Downloads only. A leading ~ is the home folder."),
                "confirm": confirm("a file is written, and the document's own file is overwritten when 'in' is left out"),
            ],
            required: ["id", "expected_name", "confirm"], effect: .update, on: "document", destructive: true),
        tool(
            "numbers_close_document", "Close a document",
            does: "Closes one open document in Numbers. With saving=yes it saves in place first; with saving=no its unsaved changes are discarded. Closing cannot be undone from here.",
            returns: "an object of the document as it was just before closing: \(documentRecordFields); closed (true); and savedBeforeClosing (true when saving was yes).",
            refuses: "saving=yes on a document that has never been saved or whose file macOS marks as an unsaved draft (Numbers would show its own save panel and wait), and \(nameRefusal).",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "saving": choice("Whether to save the document in its own file before closing: yes, or no, which discards its unsaved changes.", ["yes", "no"]),
                "confirm": confirm("the document is closed and, unless saving is yes, its unsaved changes are discarded"),
            ],
            required: ["id", "expected_name", "saving", "confirm"], effect: .delete, on: "document"),
        tool(
            "numbers_export_document", "Export a document",
            does: "Exports one open document to a new file in the format given, with the options given, and checks afterwards that the file landed. The document itself is not changed. CSV with several tables may write a folder: that is not verified. A password is only requested of Numbers: this server does not open the exported file, so that it is protected is not verified.",
            returns: "an object: exported (the path written), as (the format), protectedByPassword (whether a password was asked for) and \(documentReference).",
            refuses: "an existing file at 'to', a destination whose extension the format does not take (Numbers writes no file and reports no error for it), and a destination outside ~/Downloads.",
            properties: [
                "id": documentID,
                "to": string("Absolute path of a new file in ~/Downloads where nothing exists, such as \"~/Downloads/Budget.pdf\"; any other folder is refused before Numbers is asked, because this server can pass Numbers access to ~/Downloads only. A leading ~ is the home folder. Its extension must suit 'as': pdf for PDF, xlsx for Microsoft Excel, csv for CSV, numbers for Numbers 09."),
                "as": choice("Export format.", exportFormats),
                "excludeSummaryWorksheet": boolean("Microsoft Excel only: leave out the summary worksheet."),
                "password": string("Password to protect the exported file with. Never repeated in a result, an error or the log."),
                "passwordHint": string("Hint for that password."),
                "imageQuality": choice("Quality of the images in the export.", imageQualities),
                "includeComments": boolean("Whether to include comments."),
            ],
            required: ["id", "to", "as"], effect: .create, on: "document"),
        tool(
            "numbers_set_password", "Set a document's password",
            does: "Sets a password on one open document, so that opening it asks for it, then reads passwordProtected back. With savingInKeychain Numbers also keeps the password in the user's keychain. A password lost cannot be recovered here.",
            returns: "an object of the document after the change: \(documentRowFields). The password is never repeated.",
            refuses: "an empty password and \(nameRefusal).",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "password": string("The new password. Never repeated in a result, an error or the log."),
                "hint": string("A hint shown for the password."),
                "savingInKeychain": boolean("Whether Numbers also keeps the password in the keychain. Default false."),
                "confirm": confirm("the document is locked with this password and a lost password cannot be recovered here"),
            ],
            required: ["id", "expected_name", "password", "confirm"], effect: .update, on: "document", destructive: true),
        tool(
            "numbers_remove_password", "Remove a document's password",
            does: "Removes the password from one open document, which leaves it unprotected, then reads passwordProtected back.",
            returns: "an object of the document after the change: \(documentRowFields). The password is never repeated.",
            refuses: "an empty password, a wrong password (the document still reads as protected) and \(nameRefusal).",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "password": string("The document's current password. Never repeated in a result, an error or the log."),
                "confirm": confirm("the document is left unprotected"),
            ],
            required: ["id", "expected_name", "password", "confirm"], effect: .update, on: "document", destructive: true),
        tool(
            "numbers_print_document", "Print a document",
            does: "Prints one open document with Numbers' print command. Without printDialog the job goes at once to Numbers' default printer; a print job cannot be recalled from here.",
            returns: "an object of the document: \(documentRowFields); printed (true: Numbers accepted the job, whether paper came out is not reported), printDialog and, when given, copies, startingPage and endingPage.",
            refuses: "an endingPage before the startingPage and \(nameRefusal).",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "copies": integer("Number of copies. \(moved(1...999))", range: 1...999),
                "startingPage": integer("First page to print, from 1. \(moved(1...100_000))", range: 1...100_000),
                "endingPage": integer("Last page to print, from 1; the range includes it. \(moved(1...100_000))", range: 1...100_000),
                "printDialog": boolean("Whether Numbers shows the print dialog, which waits for someone at the keyboard. Default false."),
                "confirm": confirm("the document is sent to a printer and a print job cannot be recalled from here"),
            ],
            required: ["id", "expected_name", "confirm"], effect: .send, on: "document", openWorld: true),
    ]

    static let windowTools: [Tool] = [
        tool(
            "numbers_list_windows", "List windows",
            does: "Lists Numbers' windows, through its window elements. Windows are what is on the user's screen.",
            returns: "an object: windows, \(Configuration.defaultListLimit) to a page (at most \(Configuration.listLimitRange.upperBound)), front to back, each an object of id, name, index (1 is the front), bounds (an object of x, y, width and height), closeable, miniaturizable, miniaturized, resizable, visible, zoomable, zoomed and document (an object of the id and name of the document it shows; null when none).",
            properties: ["limit": limit("windows", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset],
            effect: .read, on: "window"),
        tool(
            "numbers_update_window", "Change a window",
            does: "Sets the properties given on one of Numbers' windows, then reads them back. This moves what is on the user's screen; setting the old values undoes it.",
            returns: "an object of the window after the change: id, name, index, bounds (an object of x, y, width and height), closeable, miniaturizable, miniaturized, resizable, visible, zoomable, zoomed and document (an object of the id and name of the document it shows; null when none).",
            refuses: "a call that sets nothing, and a window id Numbers does not list.",
            properties: [
                "id": integer("Id of a window: the 'id' field of numbers_list_windows.", range: 0...Int(Int32.max)),
                "index": integer("The window's position front to back; 1 is the front. \(moved(1...1000))", range: 1...1000),
                "bounds": [
                    "type": "object", "description": "The window's position and size on the screen, as Numbers defines them (its dictionary names no unit).",
                    "properties": [
                        "x": ["type": "integer", "description": "The left edge."], "y": ["type": "integer", "description": "The top edge."],
                        "width": ["type": "integer", "description": "The width; above 0."], "height": ["type": "integer", "description": "The height; above 0."],
                    ],
                    "required": ["x", "y", "width", "height"], "additionalProperties": false,
                ],
                "miniaturized": boolean("Whether the window is minimized to the Dock."),
                "visible": boolean("Whether the window is visible."),
                "zoomed": boolean("Whether the window is zoomed."),
            ],
            required: ["id"], effect: .update, on: "window", idempotent: true),
    ]

    static let sheetTools: [Tool] = [
        tool(
            "numbers_list_sheets", "List the sheets of a document",
            does: "Lists the sheets of one open document, with the number of each kind of element on each.",
            returns: "an object: total, sheets (\(Configuration.defaultSheetLimit) to a page, at most \(Configuration.sheetLimitRange.upperBound), in the document's order, each an object of \(sheetFields)) and \(documentReference).",
            properties: documentAddress.merging([
                "limit": limit("sheets", Configuration.sheetLimitRange, Configuration.defaultSheetLimit), "offset": offset,
            ]) { first, _ in first },
            required: ["id"], effect: .read, on: "sheet"),
        tool(
            "numbers_create_sheet", "Create a sheet",
            does: "Adds a sheet at the end of a document, optionally named, and checks that the sheet count grew. Deleting the sheet undoes it.",
            returns: "an object of the new sheet: \(sheetFields); and \(documentReference), \(sheetReference).",
            properties: documentAddress.merging(["name": string("The new sheet's name. Left out, Numbers names it.")]) { first, _ in first },
            required: ["id"], effect: .create, on: "sheet"),
        tool(
            "numbers_update_sheet", "Rename or activate a sheet",
            does: "Sets a sheet's name and/or makes it the document's active sheet, then reads both back. Renaming it again or activating the other sheet undoes it.",
            returns: "an object of the sheet after the change: \(sheetFields); and \(documentReference), \(sheetReference).",
            refuses: "a call that sets neither name nor active.",
            properties: sheetAddress.merging([
                "name": string("The sheet's new name."), "active": boolean("Make this the document's active sheet."),
            ]) { first, _ in first },
            required: ["id", "sheet"], effect: .update, on: "sheet", idempotent: true),
        tool(
            "numbers_delete_sheet", "Delete a sheet",
            does: "Deletes a sheet with everything on it, then checks that it is gone. The sheets after it move down one number. It cannot be undone from here.",
            returns: "an object of the sheet as it was: \(sheetFields); and \(documentReference), \(sheetReference).",
            refuses: "an expected_name that differs from the sheet's present name (the error gives both names).",
            properties: sheetAddress.merging([
                "expected_name": expectedSheetName, "confirm": confirm("the sheet is deleted with everything on it and this server keeps no copy of it"),
            ]) { first, _ in first },
            required: ["id", "sheet", "expected_name", "confirm"], effect: .delete, on: "sheet"),
    ]

    static let tableTools: [Tool] = [
        tool(
            "numbers_list_tables", "List the tables of a sheet",
            does: "Lists the tables of one sheet.",
            returns: "an object: total, tables (\(Configuration.defaultListLimit) to a page, at most \(Configuration.listLimitRange.upperBound), in the sheet's order, each an object of \(tableRowFields)) and \(documentReference), \(sheetReference).",
            properties: sheetAddress.merging([
                "limit": limit("tables", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset,
            ]) { first, _ in first },
            required: ["id", "sheet"], effect: .read, on: "table"),
        tool(
            "numbers_get_table", "Read one table's properties",
            does: "Reads one table's properties. It reads no cell. selectionRange is what the person has selected in Numbers at this moment.",
            returns: "an object of the table: \(tableRecordFields); and \(placeReference).",
            properties: tableAddress, required: ["id", "sheet", "table"], effect: .read, on: "table"),
        tool(
            "numbers_create_table", "Create a table",
            does: "Adds a table to a sheet with the properties given, then reads the table back and fails if Numbers made another. Deleting the table undoes it.",
            returns: "an object of the new table: \(tableRecordFields); and \(placeReference).",
            properties: merge(sheetAddress, tableProperties), required: ["id", "sheet"], effect: .create, on: "table"),
        tool(
            "numbers_update_table", "Change a table",
            does: "Changes a table's name, sizes, filtered, headerRowsFrozen, headerColumnsFrozen, locked, position, width or height, then reads them back. Lowering rowCount or columnCount discards the rows or columns cut off with their cells, and cannot be undone from here. \(contentRule)",
            returns: "an object of the table after the change: \(tableRecordFields); and \(placeReference).",
            refuses: "a call that sets nothing and \(nameRefusal).",
            properties: merge(tableAddress, tableProperties, [
                "filtered": boolean("Whether the table is filtered."),
                "headerRowsFrozen": boolean("Whether the header rows are frozen."),
                "headerColumnsFrozen": boolean("Whether the header columns are frozen."),
                "locked": boolean("Whether the table is locked."),
                "position": point("The table's top left corner on the sheet."),
                "width": integer("The table's width, as Numbers defines it (its dictionary names no unit). \(moved(Configuration.itemExtent))", range: Configuration.itemExtent),
                "height": integer("The table's height, as Numbers defines it (its dictionary names no unit). \(moved(Configuration.itemExtent))", range: Configuration.itemExtent),
                "expected_name": expectedName,
                "confirm": confirm("rows and columns removed by a lower rowCount or columnCount are discarded with their cells and this server keeps no copy of them"),
            ]),
            required: ["id", "sheet", "table", "expected_name", "confirm"], effect: .update, on: "table", destructive: true),
        tool(
            "numbers_delete_table", "Delete a table",
            does: "Deletes a table with its cells, then checks that it is gone. It cannot be undone from here.",
            returns: "an object of the table as it was: \(tableRowFields); and \(placeReference).",
            refuses: "an expected_name that differs from the table's present name (the error gives both names).",
            properties: merge(tableAddress, [
                "expected_name": expectedTableName, "confirm": confirm("the table is deleted with its cells and this server keeps no copy of it"),
            ]),
            required: ["id", "sheet", "table", "expected_name", "confirm"], effect: .delete, on: "table"),
        tool(
            "numbers_sort_table", "Sort a table",
            does: "Sorts the rows of a table by one column, ascending unless told otherwise. \(rowCounting) With no 'inRows' Numbers is sent no row range and decides which rows move: in Pages, which shares Numbers' scripting framework, one header row stayed in place when every row was sorted, but that was not run against Numbers, and a sort with several header rows or with 'inRows' is not verified in either, so pass 'inRows' starting at the first row below the header rows (with one header row and columns A to C, \"A2:C20\") to leave the header rows out of the sort. Afterwards, when the sorted column holds numbers, they are read back and checked to be in order. The order the rows had is not kept by this server. \(contentRule)",
            returns: "an object: by (the column letter), direction, rows (\"every row\" or the numbers of 'inRows', such as \"rows 2–20\"), verification (a sentence that says whether the sorted column was checked: its numbers are only checked over the rows below the header rows and above the footer rows, or over 'inRows'); and \(placeReference).",
            refuses: "a column the table does not have, rows that reach past the table, and \(nameRefusal).",
            properties: merge(tableAddress, [
                "by": ["type": ["integer", "string"], "description": .string("The column to sort by: a letter such as \"B\" or a number from 1. \(columnCounting)")],
                "direction": choice("The order. Default ascending.", ["ascending", "descending"]),
                "inRows": string("Sort only these rows, as a range such as \"A2:C20\" whose columns are the columns sorted. \(rangeRules) Default every row."),
                "expected_name": expectedName, "confirm": confirm("the rows are reordered and this server does not keep the order they had"),
            ]),
            required: ["id", "sheet", "table", "by", "expected_name", "confirm"], effect: .update, on: "table", destructive: true),
        tool(
            "numbers_transpose_table", "Transpose a table",
            does: "Swaps a table's rows and columns, then checks the sizes swapped. Header rows and columns are swapped with the rest. Transposing again undoes it.",
            returns: "an object: rowCount and columnCount of the table after the swap; and \(placeReference).",
            properties: tableAddress, required: ["id", "sheet", "table"], effect: .update, on: "table"),
    ]

    static let cellTools: [Tool] = [
        tool(
            "numbers_read_range", "Read cells of a table",
            does: "Reads a range of one table, \(Configuration.defaultRowLimit) rows to a page (at most \(Configuration.rowLimitRange.upperBound) rows, \(Configuration.maximumCellsPerRead) cells and \(Configuration.maximumColumnsPerCall) columns), one Apple event per row for each property of value, formattedValue and formula; the format properties are read once for the whole range. Reading stops after \(Configuration.cellBudgetSeconds) seconds. \(rowCounting)",
            returns: "an object: range, firstRow (first row of this page), firstColumn, rowsReturned, tableRowCount, tableColumnCount; values, formattedValues and formulas when asked for (each a list of rows, each a list of one entry per cell: a value is a number, true or false, text, null for an empty cell, or {\"date\": ISO 8601 with this Mac's offset} for a date; a formattedValue is the text as the table shows it; a formula is null where the cell holds none); format when asked for (an object of the format properties, each read once for the whole range); and \(placeReference).",
            refuses: "a range that reaches past the table, and more than \(Configuration.maximumColumnsPerCall) columns.",
            properties: merge(tableAddress, [
                "range": string(rangeText),
                "properties": list("What to read. Default: value. The format properties are read once for the whole range.", of: cellProperties + formatProperties),
                "limit": limit("rows", Configuration.rowLimitRange, Configuration.defaultRowLimit), "offset": offset,
            ]),
            required: ["id", "sheet", "table", "range"], effect: .read, on: "cell"),
        tool(
            "numbers_write_range", "Write cells of a table",
            does: "Writes a grid of values starting at the first cell of 'range', or filling it, at most \(Configuration.maximumCellsPerWrite) cells, \(Configuration.maximumColumnsPerCall) columns and \(Configuration.maximumTextPerWrite) characters of text, one Apple event per cell, stopping after \(Configuration.cellBudgetSeconds) seconds and saying which cell it stopped before (stoppedAt). A text starting with = is a formula. Numbers reads a text that looks like a number or a date as one, so \"00123\" becomes the number 123 unless the cell's format is already text; it stores true as 1 and false as 0. Afterwards every cell written is read back and the first 20 that differ are listed, each text cut at 80 characters, with their total. What a cell held is replaced and this server keeps no copy of it. \(rowCounting) \(contentRule)",
            returns: "an object: range (the cells the values cover), cellsWritten, cellsSkipped (null values), complete (false when the time limit was reached), stoppedAt (the cell it stopped before, or null), differenceCount, differences (up to 20 objects of cell, asked and found); and \(placeReference).",
            refuses: "values whose rows and columns do not match the range, more than \(Configuration.maximumCellsPerWrite) cells or \(Configuration.maximumTextPerWrite) characters of text, a range that reaches past the table, a date that does not exist, and \(nameRefusal).",
            properties: merge(tableAddress, [
                "range": string("The first cell, such as \"B2\", or the range the values fill, such as \"B2:D4\". \(rangeRules)"),
                "values": [
                    "type": "array",
                    "description": .string("Rows of values, one array per row and one value per column, all rows of the same length: [[1, \"a\"], [2, \"b\"]]. A value is a number, true or false, a text (starting with = for a formula), null to leave that cell alone, or {\"date\": text} for a date, the text as one of these forms: \(DateParsing.acceptedForms). A day or a time that does not exist is refused, never moved."),
                    "items": ["type": "array", "description": "The values of one row.", "items": ["description": "One cell's value: a number, true or false, a text, null or an object {\"date\": text}."]],
                ],
                "expected_name": expectedName, "confirm": confirm("the cells' values are replaced and this server keeps no copy of them"),
            ]),
            required: ["id", "sheet", "table", "range", "values", "expected_name", "confirm"], effect: .update, on: "cell", destructive: true),
        tool(
            "numbers_format_range", "Format cells of a table",
            does: "Sets the formatting properties given on every cell of a range, replacing the earlier formatting, then reads each back. Numbers converts colors between color profiles, so a color may read back changed by up to \(Configuration.colorProfileTolerance) of 65535 in a channel: that is accepted, and the color read back is returned. Numbers has no decimals, currency code or menu entries to set. Setting the old values undoes it.",
            returns: "an object: range (the cells set), format (an object of the properties set, each as read back); and \(placeReference).",
            refuses: "a call that sets nothing and a range that reaches past the table.",
            properties: merge(tableAddress, [
                "range": string(rangeText),
                "fontName": string("The font of the cells: a PostScript name such as \"Helvetica-Bold\" or a display name such as \"Helvetica Bold\"."),
                "fontSize": number("The font size of the cells in points.", range: 1...1000),
                "format": choice("The format of the cells.", formatNames),
                "alignment": choice("The horizontal alignment of the cells' content.", horizontalAlignments),
                "verticalAlignment": choice("The vertical alignment of the cells' content.", verticalAlignments),
                "textColor": color("The text color of the cells."), "backgroundColor": color("The background color of the cells."),
                "textWrap": boolean("Whether text wraps in the cells."),
            ]),
            required: ["id", "sheet", "table", "range"], effect: .update, on: "cell", destructive: true, idempotent: true,
            unconfirmedBecause: "Only the formatting of cells is set and no content is lost. Formatting that is the same across the range can be read with numbers_read_range (its 'properties' argument) before the call and set back with this same tool; what differs from cell to cell is not kept."),
        tool(
            "numbers_clear_range", "Clear cells of a table",
            does: "Clears the contents, formatting and style of every cell of a range, at most \(Configuration.maximumCellsPerRead) cells; the cells stay in the table. Afterwards every cell is checked to be empty. This server keeps no copy of what was there. \(contentRule)",
            returns: "an object: range, accepted (true); and \(placeReference).",
            refuses: "a range that reaches past the table, more than \(Configuration.maximumCellsPerRead) cells, and \(nameRefusal).",
            properties: merge(tableAddress, [
                "range": string(rangeText), "expected_name": expectedName,
                "confirm": confirm("the cells' contents, formatting and style are cleared and this server keeps no copy of them"),
            ]),
            required: ["id", "sheet", "table", "range", "expected_name", "confirm"], effect: .update, on: "cell", destructive: true),
        tool(
            "numbers_merge_range", "Merge cells",
            does: "Merges the cells of a range into one, which drops the contents of all but one of them. Numbers has no property that shows a merge, so success means only that Numbers accepted the event. Unmerging splits the cells again but does not restore what was dropped. \(contentRule)",
            returns: "an object: range, accepted (true); and \(placeReference).",
            refuses: "a range that reaches past the table, a range across the header rows and the body (Numbers refuses it), and \(nameRefusal).",
            properties: merge(tableAddress, [
                "range": string(rangeText), "expected_name": expectedName,
                "confirm": confirm("the cells are merged and the contents of all but one are dropped"),
            ]),
            required: ["id", "sheet", "table", "range", "expected_name", "confirm"], effect: .update, on: "cell", destructive: true),
        tool(
            "numbers_unmerge_range", "Unmerge cells",
            does: "Unmerges every merged cell in a range. Success means only that Numbers accepted the event. Merging them again undoes it.",
            returns: "an object: range, accepted (true); and \(placeReference).",
            refuses: "a range that reaches past the table.",
            properties: merge(tableAddress, ["range": string(rangeText)]),
            required: ["id", "sheet", "table", "range"], effect: .update, on: "cell", idempotent: true),
    ]

    static let lineTools: [Tool] = [
        tool(
            "numbers_create_row", "Add rows",
            does: "Adds 'count' rows above or below the row 'row', then checks the row count grew. \(rowCounting) Removing the rows undoes it.",
            returns: "an object: added (how many), nextTo (such as \"row 3\"), side, rowCount and columnCount of the table after the change; and \(placeReference).",
            refuses: "a row the table does not have.",
            properties: merge(tableAddress, [
                "row": integer("Number of the row to add next to, from 1. \(rowCounting) \(refused(Configuration.tableRows))", range: Configuration.tableRows),
                "side": choice("Whether the new rows go above or below that row.", ["above", "below"]),
                "count": integer("How many rows to add. Default 1. \(moved(1...Configuration.maximumRowsToAdd))", range: 1...Configuration.maximumRowsToAdd, default: 1),
            ]),
            required: ["id", "sheet", "table", "row", "side"], effect: .create, on: "row"),
        tool(
            "numbers_create_column", "Add columns",
            does: "Adds 'count' columns before or after the column 'column', then checks the column count grew. \(columnCounting) Removing the columns undoes it.",
            returns: "an object: added (how many), nextTo (such as \"column 3\"), side, rowCount and columnCount of the table after the change; and \(placeReference).",
            refuses: "a column the table does not have.",
            properties: merge(tableAddress, [
                "column": integer("Number of the column to add next to, from 1. \(columnCounting) \(refused(Configuration.tableColumns))", range: Configuration.tableColumns),
                "side": choice("Whether the new columns go before or after that column.", ["before", "after"]),
                "count": integer("How many columns to add. Default 1. \(moved(1...Configuration.maximumRowsToAdd))", range: 1...Configuration.maximumRowsToAdd, default: 1),
            ]),
            required: ["id", "sheet", "table", "column", "side"], effect: .create, on: "column"),
        tool(
            "numbers_update_row", "Set row heights",
            does: "Sets the height of rows firstRow to lastRow (at most \(Configuration.maximumLinesPerCall)), then reads each back. \(rowCounting) The old heights are not kept; setting them again undoes it.",
            returns: "an object: rows (such as \"2–4\"), heights (the heights read back, one per row from the first) and \(placeReference).",
            refuses: "a row the table does not have and a lastRow before firstRow.",
            properties: merge(tableAddress, [
                "firstRow": integer("Number of the first row, from 1. \(rowCounting) \(refused(Configuration.tableRows))", range: Configuration.tableRows),
                "lastRow": integer("Number of the last row, from 1; the range includes it. Default the first. \(refused(Configuration.tableRows))", range: Configuration.tableRows),
                "height": number("Height of each row, as Numbers defines it (its dictionary names no unit).", range: 1...10_000),
            ]),
            required: ["id", "sheet", "table", "firstRow", "height"], effect: .update, on: "row", destructive: true, idempotent: true,
            unconfirmedBecause: "Only the height of rows is set, a layout edit with no content lost. No tool here reads the old height, so it can be set back only if the caller knows it."),
        tool(
            "numbers_update_column", "Set column widths",
            does: "Sets the width of columns firstColumn to lastColumn (at most \(Configuration.maximumLinesPerCall)), then reads each back. \(columnCounting) The old widths are not kept; setting them again undoes it.",
            returns: "an object: columns (such as \"2–4\"), widths (the widths read back, one per column from the first) and \(placeReference).",
            refuses: "a column the table does not have and a lastColumn before firstColumn.",
            properties: merge(tableAddress, [
                "firstColumn": integer("Number of the first column, from 1. \(columnCounting) \(refused(Configuration.tableColumns))", range: Configuration.tableColumns),
                "lastColumn": integer("Number of the last column, from 1; the range includes it. Default the first. \(refused(Configuration.tableColumns))", range: Configuration.tableColumns),
                "width": number("Width of each column, as Numbers defines it (its dictionary names no unit).", range: 1...10_000),
            ]),
            required: ["id", "sheet", "table", "firstColumn", "width"], effect: .update, on: "column", destructive: true, idempotent: true,
            unconfirmedBecause: "Only the width of columns is set, a layout edit with no content lost. No tool here reads the old width, so it can be set back only if the caller knows it."),
        tool(
            "numbers_delete_rows", "Remove rows",
            does: "Removes rows firstRow to lastRow with their cells (at most \(Configuration.maximumLinesPerCall)), then checks the row count fell. \(rowCounting) It cannot be undone from here.",
            returns: "an object: removed (such as \"rows 2–4\"), rowCount and columnCount of the table after the removal; and \(placeReference).",
            refuses: "a row the table does not have, a lastRow before firstRow, and \(nameRefusal).",
            properties: merge(tableAddress, [
                "firstRow": integer("Number of the first row to remove, from 1. \(rowCounting) \(refused(Configuration.tableRows))", range: Configuration.tableRows),
                "lastRow": integer("Number of the last row to remove, from 1; the range includes it. Default the first. \(refused(Configuration.tableRows))", range: Configuration.tableRows),
                "expected_name": expectedName, "confirm": confirm("the rows are removed with their cells and this server keeps no copy of them"),
            ]),
            required: ["id", "sheet", "table", "firstRow", "expected_name", "confirm"], effect: .delete, on: "row"),
        tool(
            "numbers_delete_columns", "Remove columns",
            does: "Removes columns firstColumn to lastColumn with their cells (at most \(Configuration.maximumLinesPerCall)), then checks the column count fell. \(columnCounting) It cannot be undone from here.",
            returns: "an object: removed (such as \"columns 2–3\"), rowCount and columnCount of the table after the removal; and \(placeReference).",
            refuses: "a column the table does not have, a lastColumn before firstColumn, and \(nameRefusal).",
            properties: merge(tableAddress, [
                "firstColumn": integer("Number of the first column to remove, from 1. \(columnCounting) \(refused(Configuration.tableColumns))", range: Configuration.tableColumns),
                "lastColumn": integer("Number of the last column to remove, from 1; the range includes it. Default the first. \(refused(Configuration.tableColumns))", range: Configuration.tableColumns),
                "expected_name": expectedName, "confirm": confirm("the columns are removed with their cells and this server keeps no copy of them"),
            ]),
            required: ["id", "sheet", "table", "firstColumn", "expected_name", "confirm"], effect: .delete, on: "column"),
    ]

    static let itemClassNames = ItemClass.allCases.map(\.rawValue)
    static let itemAddress: [String: Value] = merge(sheetAddress, [
        "class": choice("Class of the item.", itemClassNames),
        "index": integer("Number of the item among those of its class on the sheet, from 1, as the 'index' of its row in numbers_list_items. Numbers shifts the numbers when an item is deleted.", range: 1...10_000_000),
    ])

    static let itemTools: [Tool] = [
        tool(
            "numbers_list_items", "List the items on a sheet",
            does: "Lists the shapes, text items, lines, images, charts, groups, movies and audio clips directly on one sheet. Tables are not items here.",
            returns: "an object: total, counts (the number of items on the sheet of each class, or of the class asked for), items (\(Configuration.defaultListLimit) to a page, at most \(Configuration.listLimitRange.upperBound), ordered by class (shape, text item, line, image, chart, group, movie, audio clip) and then by index, each an object of class, index (from 1 among its class), position (an object of x and y), width and height) and \(documentReference), \(sheetReference).",
            properties: merge(sheetAddress, [
                "class": choice("Only items of this class.", itemClassNames),
                "limit": limit("items", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset,
            ]),
            required: ["id", "sheet"], effect: .read, on: "item"),
        tool(
            "numbers_get_item", "Read one item",
            does: "Reads every property Numbers' dictionary gives the class of one item. backgroundFillType is read only.",
            returns: "an object of the item: \(itemFields); and \(documentReference), \(sheetReference). An objectText comes in a window of \(ToolStandard.usualPage) characters (at most \(ToolStandard.longestResult / 2)).",
            properties: merge(itemAddress, [
                "character_offset": integer("Characters of objectText to skip. \(moved(Configuration.offsetRange))", range: Configuration.offsetRange, default: 0),
                "max_characters": integer("Most characters of objectText to return. \(moved(1...(ToolStandard.longestResult / 2)))", range: 1...(ToolStandard.longestResult / 2), default: ToolStandard.usualPage),
            ]),
            required: ["id", "sheet", "class", "index"], effect: .read, on: "item"),
        tool(
            "numbers_create_item", "Create an item on a sheet",
            does: "Adds a shape, text item, line, image or chart to a sheet with the properties given, then reads them back. Movies, audio clips, groups and tables cannot be created here. A shape's fill cannot be set, and a chart's data, type and title are not in Numbers' dictionary: none of them can be set or read here. Deleting the item undoes it.",
            returns: "an object of the new item: \(itemFields), without objectText; and \(documentReference), \(sheetReference).",
            refuses: "a property the class does not have and an image file that is not there.",
            properties: merge(sheetAddress, itemProperties, [
                "class": choice("Class to make.", ItemClass.creatable.map(\.rawValue)),
                "file": string("An image's source file: the absolute path of an existing file in ~/Desktop, ~/Documents, ~/Downloads or ~/Code; a leading ~ is the home folder. Only for class image."),
            ]),
            required: ["id", "sheet", "class"], effect: .create, on: "item"),
        tool(
            "numbers_update_item", "Change an item",
            does: "Sets the properties given on one item, then reads them back; a property left out stays as it is. Each class takes only its own: shape and text item position, width, height, locked, rotation, opacity, reflectionShowing, reflectionValue and objectText; line position, width, height, locked, startPoint, endPoint, rotation, reflectionShowing and reflectionValue; image position, width, height, locked, description, fileName, opacity, rotation, reflectionShowing and reflectionValue; movie the same frame plus fileName, movieVolume, opacity, rotation, reflectionShowing, reflectionValue and repetitionMethod; audio clip position, width, height, locked, fileName, clipVolume and repetitionMethod; chart position, width, height and locked; group position, width, height and rotation. A shape's fill cannot be set. This server keeps no copy of the old values. \(contentRule)",
            returns: "an object of the item after the change: \(itemFields), without objectText; and \(documentReference), \(sheetReference).",
            refuses: "a property the class does not have, a call that sets nothing, an image, movie or audio file that is not there, and \(nameRefusal).",
            properties: merge(itemAddress, itemProperties, [
                "expected_name": expectedName, "confirm": confirm("the item's properties are replaced and this server keeps no copy of the old ones"),
            ]),
            required: ["id", "sheet", "class", "index", "expected_name", "confirm"], effect: .update, on: "item", destructive: true),
        tool(
            "numbers_delete_item", "Delete an item",
            does: "Deletes one item from a sheet, then checks it is gone. The later items of its class move down one number. It cannot be undone from here.",
            returns: "an object of the item as it was: class, index, position (an object of x and y), width and height; and \(documentReference), \(sheetReference).",
            refuses: "\(nameRefusal).",
            properties: merge(itemAddress, [
                "expected_name": expectedName, "confirm": confirm("the item is deleted and this server keeps no copy of it"),
            ]),
            required: ["id", "sheet", "class", "index", "expected_name", "confirm"], effect: .delete, on: "item"),
    ]
}
