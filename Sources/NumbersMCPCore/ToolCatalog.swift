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
        _ name: String, _ title: String, does: String,
        properties: [String: Value] = [:], required: [String] = [], effect: ToolEffect, on kind: String,
        destructive: Bool = false, idempotent: Bool = false, openWorld: Bool = false, unconfirmedBecause: String? = nil
    ) -> Tool {
        var schema: [String: Value] = [
            "type": "object", "properties": .object(properties), "additionalProperties": false,
        ]
        if !required.isEmpty { schema["required"] = .array(required.map { .string($0) }) }
        return Tool(
            name: name, title: title, description: does, inputSchema: .object(schema),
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

    static func number(_ description: String, range: ClosedRange<Double>) -> Value {
        [
            "type": "number", "description": .string(description),
            "minimum": .double(range.lowerBound), "maximum": .double(range.upperBound),
        ]
    }

    static func choice(_ description: String, _ options: [String], default fallback: String? = nil) -> Value {
        var schema: [String: Value] = ["type": "string", "description": .string(description), "enum": .array(options.map { .string($0) })]
        if let fallback { schema["default"] = .string(fallback) }
        return .object(schema)
    }

    static func list(_ description: String, of values: [String], default fallback: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": "array", "description": .string(description),
            "items": ["type": "string", "enum": .array(values.map { .string($0) })],
        ]
        if !fallback.isEmpty { schema["default"] = .array(fallback.map { .string($0) }) }
        return .object(schema)
    }

    static func point(_ description: String) -> Value {
        [
            "type": "object", "description": .string(description),
            "properties": [
                "x": ["type": "integer", "minimum": .int(Configuration.itemCoordinate.lowerBound), "maximum": .int(Configuration.itemCoordinate.upperBound)],
                "y": ["type": "integer", "minimum": .int(Configuration.itemCoordinate.lowerBound), "maximum": .int(Configuration.itemCoordinate.upperBound)],
            ],
            "required": ["x", "y"], "additionalProperties": false,
        ]
    }

    static func color(_ description: String) -> Value {
        let channel: Value = ["type": "integer", "minimum": 0, "maximum": 65535]
        return [
            "type": "object", "description": .string(description),
            "properties": ["red": channel, "green": channel, "blue": channel],
            "required": ["red", "green", "blue"], "additionalProperties": false,
        ]
    }

    static let acknowledgementLead = "Acknowledges that "

    static func confirm(_ acknowledged: String) -> Value {
        boolean(acknowledgementLead + acknowledged + ".")
    }

    static func acknowledgement(of tool: Tool) -> String {
        let text = tool.inputSchema.objectValue?["properties"]?.objectValue?["confirm"]?.objectValue?["description"]?.stringValue ?? ""
        guard text.hasPrefix(acknowledgementLead), text.hasSuffix(".") else {
            return "its effect, as the tool's name says"
        }
        return String(text.dropFirst(acknowledgementLead.count).dropLast())
    }

    static let documentID = string("Id of an open document.")
    static let expectedName = string("The document's present name.")
    static let expectedSheetName = string("The sheet's present name.")
    static let expectedTableName = string("The table's present name.")

    static let sheetNumber = integer("Number of the sheet in the document, from 1.", range: 1...10_000_000)
    static let tableNumber = integer("Number of the table in its sheet, from 1.", range: 1...10_000_000)

    static func limit(_ rows: String, _ range: ClosedRange<Int>, _ fallback: Int) -> Value {
        integer("Most \(rows) to return.", range: range, default: fallback)
    }

    static let offset = integer("Rows to skip before the first one returned.", range: Configuration.offsetRange, default: 0)

    static let documentAddress: [String: Value] = ["id": documentID]
    static let sheetAddress: [String: Value] = ["id": documentID, "sheet": sheetNumber]
    static let tableAddress: [String: Value] = ["id": documentID, "sheet": sheetNumber, "table": tableNumber]

    static let rangeText = "A cell or range such as \"B2\" or \"A1:C9\", counted from the table's first row and column."
    static let rowCounting = "Row number, from 1, counted from the table's first row."
    static let columnCounting = "Column number, from 1, counted from the table's first column."

    static let tableProperties: [String: Value] = [
        "name": string("The table's name."),
        "rowCount": integer("Number of rows, header and footer rows included.", range: Configuration.tableRows),
        "columnCount": integer("Number of columns, header columns included.", range: Configuration.tableColumns),
        "headerRowCount": integer("Number of header rows.", range: Configuration.headerOrFooterCount),
        "headerColumnCount": integer("Number of header columns.", range: Configuration.headerOrFooterCount),
        "footerRowCount": integer("Number of footer rows.", range: Configuration.headerOrFooterCount),
    ]

    static let itemProperties: [String: Value] = [
        "position": point("The item's top left corner on the sheet."),
        "width": integer("The item's width.", range: Configuration.itemExtent),
        "height": integer("The item's height.", range: Configuration.itemExtent),
        "locked": boolean("Whether the item is locked."),
        "rotation": integer("The item's rotation in degrees.", range: Configuration.rotation),
        "opacity": integer("The item's opacity in percent.", range: Configuration.percentage),
        "reflectionShowing": boolean("Whether the item shows a reflection."),
        "reflectionValue": integer("The item's reflection in percent.", range: Configuration.percentage),
        "objectText": string("The text inside a shape or text item."),
        "startPoint": point("Where a line starts."),
        "endPoint": point("Where a line ends."),
        "description": string("An image's description, read aloud by VoiceOver."),
        "fileName": string("Absolute path of the file of an image, movie or audio clip."),
        "movieVolume": integer("A movie's volume in percent.", range: Configuration.percentage),
        "clipVolume": integer("An audio clip's volume in percent.", range: Configuration.percentage),
        "repetitionMethod": choice("If or how a movie or audio clip repeats.", repetitionMethods),
    ]

    static func merge(_ parts: [String: Value]...) -> [String: Value] {
        parts.reduce(into: [:]) { result, part in result.merge(part) { first, _ in first } }
    }

    public static func all() -> [Tool] {
        statusTools + documentTools + windowTools + sheetTools + tableTools + cellTools + lineTools + itemTools
    }

    static let statusTools: [Tool] = [
        ChosenFolders.tool(prefix: "numbers"),
        tool(
            "numbers_status", "Numbers availability",
            does: "Checks whether Numbers is installed, running and controllable by this server, and shows the chosen folders.",
            effect: .read, on: "application")
    ]

    static let documentTools: [Tool] = [
        tool(
            "numbers_list_documents", "List open documents",
            does: "Lists the documents open in Numbers.",
            properties: ["limit": limit("documents", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset],
            effect: .read, on: "document"),
        tool(
            "numbers_get_document", "Read one open document",
            does: "Reads the properties, template and active sheet of one open document.",
            properties: documentAddress, required: ["id"], effect: .read, on: "document"),
        tool(
            "numbers_list_templates", "List templates",
            does: "Lists the templates Numbers offers for new documents.",
            properties: ["limit": limit("templates", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset],
            effect: .read, on: "template"),
        tool(
            "numbers_create_document", "Create a document",
            does: "Creates a new unsaved document in Numbers, from the default template, a template or a template file.",
            properties: [
                "documentTemplate": string("Id of a template."),
                "withData": string("Absolute path of a template file to make the document from, instead of documentTemplate."),
            ],
            effect: .create, on: "document"),
        tool(
            "numbers_open_document", "Open a document",
            does: "Opens a Numbers file as a document in Numbers.",
            properties: ["file": string("Absolute path of the Numbers file to open.")],
            required: ["file"], effect: .create, on: "document", idempotent: true),
        tool(
            "numbers_save_document", "Save a document",
            does: "Saves one open document in its own file, or in a new file in a chosen folder.",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "in": string("Absolute path of the new .numbers file to save the document in; omitted, it is saved in its own file."),
                "confirm": confirm("a file is written, and the document's own file is overwritten when no new file is given"),
            ],
            required: ["id", "expected_name", "confirm"], effect: .update, on: "document", destructive: true),
        tool(
            "numbers_close_document", "Close a document",
            does: "Closes one open document in Numbers, saving or discarding its unsaved changes.",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "saving": choice("Whether to save the document in its own file before closing.", ["yes", "no"]),
                "confirm": confirm("the document is closed and, unless saving is yes, its unsaved changes are discarded"),
            ],
            required: ["id", "expected_name", "saving", "confirm"], effect: .delete, on: "document"),
        tool(
            "numbers_export_document", "Export a document",
            does: "Exports one open document to a new file as PDF, Excel, CSV or an older Numbers format.",
            properties: [
                "id": documentID,
                "to": string("Absolute path of the new file to write, with the extension of the format."),
                "as": choice("Export format.", exportFormats),
                "excludeSummaryWorksheet": boolean("Microsoft Excel only: leave out the summary worksheet."),
                "password": string("Password to protect the exported file with."),
                "passwordHint": string("Hint for that password."),
                "imageQuality": choice("Quality of the images in the export.", imageQualities),
                "includeComments": boolean("Whether to include comments."),
            ],
            required: ["id", "to", "as"], effect: .create, on: "document"),
        tool(
            "numbers_set_password", "Set a document's password",
            does: "Sets a password on one open document.",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "password": string("The new password."),
                "hint": string("A hint shown for the password."),
                "savingInKeychain": boolean("Whether Numbers also keeps the password in the keychain."),
                "confirm": confirm("the document is locked with this password"),
            ],
            required: ["id", "expected_name", "password", "confirm"], effect: .update, on: "document", destructive: true),
        tool(
            "numbers_remove_password", "Remove a document's password",
            does: "Removes the password from one open document.",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "password": string("The document's current password."),
                "confirm": confirm("the document is left unprotected"),
            ],
            required: ["id", "expected_name", "password", "confirm"], effect: .update, on: "document", destructive: true),
        tool(
            "numbers_print_document", "Print a document",
            does: "Prints one open document on a printer.",
            properties: [
                "id": documentID, "expected_name": expectedName,
                "copies": integer("Number of copies.", range: 1...999),
                "startingPage": integer("First page to print, from 1.", range: 1...100_000),
                "endingPage": integer("Last page to print, from 1; the range includes it.", range: 1...100_000),
                "printDialog": boolean("Whether Numbers shows the print dialog."),
                "confirm": confirm("the document is sent to a printer"),
            ],
            required: ["id", "expected_name", "confirm"], effect: .run, on: "document", openWorld: true),
    ]

    static let windowTools: [Tool] = [
        tool(
            "numbers_list_windows", "List windows",
            does: "Lists Numbers' windows, front to back.",
            properties: ["limit": limit("windows", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset],
            effect: .read, on: "window"),
        tool(
            "numbers_update_window", "Change a window",
            does: "Changes the position, size or state of one of Numbers' windows.",
            properties: [
                "id": integer("Id of a window.", range: 0...Int(Int32.max)),
                "index": integer("The window's position front to back; 1 is the front.", range: 1...1000),
                "bounds": [
                    "type": "object", "description": "The window's position and size on the screen.",
                    "properties": [
                        "x": ["type": "integer", "description": "The left edge."], "y": ["type": "integer", "description": "The top edge."],
                        "width": ["type": "integer", "description": "The width."], "height": ["type": "integer", "description": "The height."],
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
            does: "Lists the sheets of one open document with the count of each kind of element on them.",
            properties: documentAddress.merging([
                "limit": limit("sheets", Configuration.sheetLimitRange, Configuration.defaultSheetLimit), "offset": offset,
            ]) { first, _ in first },
            required: ["id"], effect: .read, on: "sheet"),
        tool(
            "numbers_create_sheet", "Create a sheet",
            does: "Adds a sheet to the end of a document.",
            properties: documentAddress.merging(["name": string("The new sheet's name.")]) { first, _ in first },
            required: ["id"], effect: .create, on: "sheet"),
        tool(
            "numbers_update_sheet", "Rename or activate a sheet",
            does: "Renames a sheet or makes it the document's active sheet.",
            properties: sheetAddress.merging([
                "name": string("The sheet's new name."), "active": boolean("Make this the document's active sheet."),
            ]) { first, _ in first },
            required: ["id", "sheet"], effect: .update, on: "sheet", idempotent: true),
        tool(
            "numbers_delete_sheet", "Delete a sheet",
            does: "Deletes a sheet with everything on it.",
            properties: sheetAddress.merging([
                "expected_name": expectedSheetName, "confirm": confirm("the sheet is deleted with everything on it and this server keeps no copy of it"),
            ]) { first, _ in first },
            required: ["id", "sheet", "expected_name", "confirm"], effect: .delete, on: "sheet"),
    ]

    static let tableTools: [Tool] = [
        tool(
            "numbers_list_tables", "List the tables of a sheet",
            does: "Lists the tables of one sheet.",
            properties: sheetAddress.merging([
                "limit": limit("tables", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset,
            ]) { first, _ in first },
            required: ["id", "sheet"], effect: .read, on: "table"),
        tool(
            "numbers_get_table", "Read one table's properties",
            does: "Reads the properties of one table, not its cells.",
            properties: tableAddress, required: ["id", "sheet", "table"], effect: .read, on: "table"),
        tool(
            "numbers_create_table", "Create a table",
            does: "Adds a table to a sheet.",
            properties: merge(sheetAddress, tableProperties), required: ["id", "sheet"], effect: .create, on: "table"),
        tool(
            "numbers_update_table", "Change a table",
            does: "Changes a table's name, header and footer counts, freezing, lock, position or dimensions.",
            properties: merge(tableAddress, tableProperties, [
                "filtered": boolean("Whether the table is filtered."),
                "headerRowsFrozen": boolean("Whether the header rows are frozen."),
                "headerColumnsFrozen": boolean("Whether the header columns are frozen."),
                "locked": boolean("Whether the table is locked."),
                "position": point("The table's top left corner on the sheet."),
                "width": integer("The table's width.", range: Configuration.itemExtent),
                "height": integer("The table's height.", range: Configuration.itemExtent),
            ]),
            required: ["id", "sheet", "table"], effect: .update, on: "table", idempotent: true),
        tool(
            "numbers_delete_table", "Delete a table",
            does: "Deletes a table with its cells.",
            properties: merge(tableAddress, [
                "expected_name": expectedTableName, "confirm": confirm("the table is deleted with its cells and this server keeps no copy of it"),
            ]),
            required: ["id", "sheet", "table", "expected_name", "confirm"], effect: .delete, on: "table"),
        tool(
            "numbers_sort_table", "Sort a table",
            does: "Sorts the rows of a table by one column.",
            properties: merge(tableAddress, [
                "by": ["type": ["integer", "string"], "description": .string("The column to sort by, as a letter or a number from 1.")],
                "direction": choice("The order.", ["ascending", "descending"], default: "ascending"),
                "inRows": string("Sort only these rows, as a range whose columns are the columns sorted; omitted, every row."),
                "expected_name": expectedName, "confirm": confirm("the rows are reordered"),
            ]),
            required: ["id", "sheet", "table", "by", "expected_name", "confirm"], effect: .update, on: "table", destructive: true),
        tool(
            "numbers_transpose_table", "Transpose a table",
            does: "Swaps the rows and columns of a table.",
            properties: tableAddress, required: ["id", "sheet", "table"], effect: .update, on: "table"),
    ]

    static let cellTools: [Tool] = [
        tool(
            "numbers_read_range", "Read cells of a table",
            does: "Reads the values, formatted values, formulas or formatting of a range of cells in one table.",
            properties: merge(tableAddress, [
                "range": string(rangeText),
                "properties": list("What to read.", of: cellProperties + formatProperties, default: ["value"]),
                "limit": limit("rows", Configuration.rowLimitRange, Configuration.defaultRowLimit), "offset": offset,
            ]),
            required: ["id", "sheet", "table", "range"], effect: .read, on: "cell"),
        tool(
            "numbers_write_range", "Write cells of a table",
            does: "Writes values or formulas into a range of cells in one table.",
            properties: merge(tableAddress, [
                "range": string("The first cell, or the range the values fill."),
                "values": [
                    "type": "array",
                    "description": .string("Rows of cell values: a number, true or false, text (= starts a formula), null to skip a cell, or {\"date\": text}."),
                    "items": ["type": "array", "description": "The values of one row.", "items": ["description": "One cell's value."]],
                ],
                "expected_name": expectedName, "confirm": confirm("the cells' values are replaced and this server keeps no copy of them"),
            ]),
            required: ["id", "sheet", "table", "range", "values", "expected_name", "confirm"], effect: .update, on: "cell", destructive: true),
        tool(
            "numbers_format_range", "Format cells of a table",
            does: "Sets the font, format, alignment, colors and wrapping of a range of cells.",
            properties: merge(tableAddress, [
                "range": string(rangeText),
                "fontName": string("The font name of the cells."),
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
            does: "Clears the contents, formatting and style of a range of cells.",
            properties: merge(tableAddress, [
                "range": string(rangeText), "expected_name": expectedName,
                "confirm": confirm("the cells' contents, formatting and style are cleared and this server keeps no copy of them"),
            ]),
            required: ["id", "sheet", "table", "range", "expected_name", "confirm"], effect: .update, on: "cell", destructive: true),
        tool(
            "numbers_merge_range", "Merge cells",
            does: "Merges the cells of a range into one.",
            properties: merge(tableAddress, [
                "range": string(rangeText), "expected_name": expectedName,
                "confirm": confirm("the cells are merged and the contents of all but one are dropped"),
            ]),
            required: ["id", "sheet", "table", "range", "expected_name", "confirm"], effect: .update, on: "cell", destructive: true),
        tool(
            "numbers_unmerge_range", "Unmerge cells",
            does: "Unmerges the merged cells in a range.",
            properties: merge(tableAddress, ["range": string(rangeText)]),
            required: ["id", "sheet", "table", "range"], effect: .update, on: "cell", idempotent: true),
    ]

    static let lineTools: [Tool] = [
        tool(
            "numbers_create_row", "Add rows",
            does: "Adds rows above or below a row of a table.",
            properties: merge(tableAddress, [
                "row": integer("Number of the row to add next to.", range: Configuration.tableRows),
                "side": choice("Whether the new rows go above or below that row.", ["above", "below"]),
                "count": integer("How many rows to add.", range: 1...Configuration.maximumRowsToAdd, default: 1),
            ]),
            required: ["id", "sheet", "table", "row", "side"], effect: .create, on: "row"),
        tool(
            "numbers_create_column", "Add columns",
            does: "Adds columns before or after a column of a table.",
            properties: merge(tableAddress, [
                "column": integer("Number of the column to add next to.", range: Configuration.tableColumns),
                "side": choice("Whether the new columns go before or after that column.", ["before", "after"]),
                "count": integer("How many columns to add.", range: 1...Configuration.maximumRowsToAdd, default: 1),
            ]),
            required: ["id", "sheet", "table", "column", "side"], effect: .create, on: "column"),
        tool(
            "numbers_update_row", "Set row heights",
            does: "Sets the height of rows of a table.",
            properties: merge(tableAddress, [
                "firstRow": integer("Number of the first row.", range: Configuration.tableRows),
                "lastRow": integer("Number of the last row, included; omitted, the first.", range: Configuration.tableRows),
                "height": number("Height of each row.", range: 1...10_000),
            ]),
            required: ["id", "sheet", "table", "firstRow", "height"], effect: .update, on: "row", destructive: true, idempotent: true,
            unconfirmedBecause: "Only the height of rows is set, a layout edit with no content lost. No tool here reads the old height, so it can be set back only if the caller knows it."),
        tool(
            "numbers_update_column", "Set column widths",
            does: "Sets the width of columns of a table.",
            properties: merge(tableAddress, [
                "firstColumn": integer("Number of the first column.", range: Configuration.tableColumns),
                "lastColumn": integer("Number of the last column, included; omitted, the first.", range: Configuration.tableColumns),
                "width": number("Width of each column.", range: 1...10_000),
            ]),
            required: ["id", "sheet", "table", "firstColumn", "width"], effect: .update, on: "column", destructive: true, idempotent: true,
            unconfirmedBecause: "Only the width of columns is set, a layout edit with no content lost. No tool here reads the old width, so it can be set back only if the caller knows it."),
        tool(
            "numbers_delete_rows", "Remove rows",
            does: "Removes rows of a table with their cells.",
            properties: merge(tableAddress, [
                "firstRow": integer("Number of the first row to remove.", range: Configuration.tableRows),
                "lastRow": integer("Number of the last row to remove, included; omitted, the first.", range: Configuration.tableRows),
                "expected_name": expectedName, "confirm": confirm("the rows are removed with their cells and this server keeps no copy of them"),
            ]),
            required: ["id", "sheet", "table", "firstRow", "expected_name", "confirm"], effect: .delete, on: "row"),
        tool(
            "numbers_delete_columns", "Remove columns",
            does: "Removes columns of a table with their cells.",
            properties: merge(tableAddress, [
                "firstColumn": integer("Number of the first column to remove.", range: Configuration.tableColumns),
                "lastColumn": integer("Number of the last column to remove, included; omitted, the first.", range: Configuration.tableColumns),
                "expected_name": expectedName, "confirm": confirm("the columns are removed with their cells and this server keeps no copy of them"),
            ]),
            required: ["id", "sheet", "table", "firstColumn", "expected_name", "confirm"], effect: .delete, on: "column"),
    ]

    static let itemClassNames = ItemClass.allCases.map(\.rawValue)
    static let itemAddress: [String: Value] = merge(sheetAddress, [
        "class": choice("Class of the item.", itemClassNames),
        "index": integer("Number of the item among those of its class on the sheet.", range: 1...10_000_000),
    ])

    static let itemTools: [Tool] = [
        tool(
            "numbers_list_items", "List the items on a sheet",
            does: "Lists the shapes, text items, lines, images, charts, groups, movies and audio clips on one sheet.",
            properties: merge(sheetAddress, [
                "class": choice("Only items of this class.", itemClassNames),
                "limit": limit("items", Configuration.listLimitRange, Configuration.defaultListLimit), "offset": offset,
            ]),
            required: ["id", "sheet"], effect: .read, on: "item"),
        tool(
            "numbers_get_item", "Read one item",
            does: "Reads the properties of one item on a sheet.",
            properties: merge(itemAddress, [
                "character_offset": integer("Characters of objectText to skip.", range: Configuration.offsetRange, default: 0),
                "max_characters": integer("Most characters of objectText to return.", range: 1...(ToolStandard.longestResult / 2), default: ToolStandard.usualPage),
            ]),
            required: ["id", "sheet", "class", "index"], effect: .read, on: "item"),
        tool(
            "numbers_create_item", "Create an item on a sheet",
            does: "Adds a shape, text item, line, image or chart to a sheet.",
            properties: merge(sheetAddress, itemProperties, [
                "class": choice("Class to make.", ItemClass.creatable.map(\.rawValue)),
                "file": string("Absolute path of an image's source file."),
            ]),
            required: ["id", "sheet", "class"], effect: .create, on: "item"),
        tool(
            "numbers_update_item", "Change an item",
            does: "Changes the properties of one item on a sheet.",
            properties: merge(itemAddress, itemProperties, [
                "expected_name": expectedName, "confirm": confirm("the item's properties are replaced and this server keeps no copy of the old ones"),
            ]),
            required: ["id", "sheet", "class", "index", "expected_name", "confirm"], effect: .update, on: "item", destructive: true),
        tool(
            "numbers_delete_item", "Delete an item",
            does: "Deletes one item from a sheet.",
            properties: merge(itemAddress, [
                "expected_name": expectedName, "confirm": confirm("the item is deleted and this server keeps no copy of it"),
            ]),
            required: ["id", "sheet", "class", "index", "expected_name", "confirm"], effect: .delete, on: "item"),
    ]
}
