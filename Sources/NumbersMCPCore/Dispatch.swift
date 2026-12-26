import Foundation

struct Reply: Sendable {
    var text: String
    var objects: [TouchedObject]
    var count: Int?
}

public struct NumbersTools: ToolHandler {
    let store: any NumbersStore
    let files: any FileInspector
    let access: AccessFolders
    let timeout: Duration

    public init(
        store: any NumbersStore, files: any FileInspector = LocalFileInspector(), access: AccessFolders = AccessFolders(),
        timeout: Duration = Configuration.callTimeout
    ) {
        self.store = store
        self.files = files
        self.access = access
        self.timeout = timeout
    }

    public func handle(_ parameters: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let trail = FinderAlias.Trail()
        let outcome = await FinderAlias.$trail.withValue(trail) {
            await ToolStandard.$noticesAddedLater.withValue({ trail.notices }) {
                await Deadline.run(within: timeout) {
                    do {
                        return Result<Reply, any Error>.success(try await run(parameters))
                    } catch {
                        return .failure(error)
                    }
                }
            }
        }
        switch outcome {
        case .success(let reply)?:
            return ToolOutput(text: ToolStandard.withNotices(trail.notices, reply.text), objects: reply.objects, count: reply.count)
        case .failure(let error)?:
            return failure(error, call: parameters, since: started, notices: trail.notices)
        case nil:
            let tool = ToolCatalog.all().first { $0.name == parameters.name }
            return failure(
                ToolError.timedOut(seconds: Int(timeout.components.seconds), changes: tool?.annotations.readOnlyHint != true),
                call: parameters, since: started, notices: trail.notices)
        }
    }

    static func carriesPassword(_ arguments: [String: Value]?) -> Bool {
        guard let password = arguments?["password"]?.stringValue else { return false }
        return !password.isEmpty
    }

    private func failure(_ error: any Error, call: ToolCall, since started: ContinuousClock.Instant, notices: [String]) -> ToolOutput {
        var cause = error
        var objects: [TouchedObject] = []
        if let stored = error as? StoreFailure {
            cause = stored.error
            objects = stored.objects
        }
        Diagnostics.toolFailed(call.name, error: cause, since: started)
        let message: String
        if let toolError = cause as? ToolError {
            message = toolError.message
        } else if let failure = cause as? EventFailure {
            message = Self.message(for: failure.withholdingMessage(Self.carriesPassword(call.arguments)), tool: call.name)
        } else {
            message = ToolError.numbersFailure("Numbers answered with something this server did not expect.").message
        }
        return ToolOutput(failure: Diagnostics.kind(of: cause), text: ToolStandard.withNotices(notices, message), objects: objects)
    }

    static func message(for failure: EventFailure, tool: String) -> String {
        switch failure.number {
        case EventFailure.permissionRefused:
            return ToolError.availabilityMessage(.automationDenied)
        case EventFailure.consentRequired:
            return ToolError.availabilityMessage(.consentNotGranted)
        case EventFailure.notRunning, EventFailure.connectionInvalid:
            return ToolError.availabilityMessage(.notRunning)
        case EventFailure.timedOut:
            let changes = ToolCatalog.all().first { $0.name == tool }?.annotations.readOnlyHint != true
            return ToolError.timedOut(seconds: Int(NumbersSession.defaultEventTimeout.components.seconds), changes: changes).message
        default:
            return ToolError(failure).message
        }
    }

    typealias Handler = @Sendable (NumbersTools, Arguments) async throws -> Reply

    private static let handlers: [String: Handler] = [
        "numbers_list_documents": { try await $0.listDocuments($1) },
        "numbers_get_document": { try await $0.getDocument($1) },
        "numbers_list_templates": { try await $0.listTemplates($1) },
        "numbers_list_windows": { try await $0.listWindows($1) },
        "numbers_list_sheets": { try await $0.listSheets($1) },
        "numbers_list_tables": { try await $0.listTables($1) },
        "numbers_get_table": { try await $0.getTable($1) },
        "numbers_read_range": { try await $0.readRange($1) },
        "numbers_list_items": { try await $0.listItems($1) },
        "numbers_get_item": { try await $0.getItem($1) },
        "numbers_create_document": { try await $0.createDocument($1) },
        "numbers_open_document": { try await $0.openDocument($1) },
        "numbers_save_document": { try await $0.saveDocument($1) },
        "numbers_close_document": { try await $0.closeDocument($1) },
        "numbers_export_document": { try await $0.exportDocument($1) },
        "numbers_set_password": { try await $0.setPassword($1) },
        "numbers_remove_password": { try await $0.removePassword($1) },
        "numbers_print_document": { try await $0.printDocument($1) },
        "numbers_update_window": { try await $0.updateWindow($1) },
        "numbers_create_sheet": { try await $0.createSheet($1) },
        "numbers_update_sheet": { try await $0.updateSheet($1) },
        "numbers_delete_sheet": { try await $0.deleteSheet($1) },
        "numbers_create_table": { try await $0.createTable($1) },
        "numbers_update_table": { try await $0.updateTable($1) },
        "numbers_delete_table": { try await $0.deleteTable($1) },
        "numbers_write_range": { try await $0.writeRange($1) },
        "numbers_format_range": { try await $0.formatRange($1) },
        "numbers_clear_range": { try await $0.clearRange($1) },
        "numbers_merge_range": { try await $0.mergeRange($1) },
        "numbers_unmerge_range": { try await $0.unmergeRange($1) },
        "numbers_sort_table": { try await $0.sortTable($1) },
        "numbers_transpose_table": { try await $0.transposeTable($1) },
        "numbers_create_row": { try await $0.addRows($1) },
        "numbers_create_column": { try await $0.addColumns($1) },
        "numbers_update_row": { try await $0.updateRows($1) },
        "numbers_update_column": { try await $0.updateColumns($1) },
        "numbers_delete_rows": { try await $0.removeRows($1) },
        "numbers_delete_columns": { try await $0.removeColumns($1) },
        "numbers_create_item": { try await $0.createItem($1) },
        "numbers_update_item": { try await $0.updateItem($1) },
        "numbers_delete_item": { try await $0.deleteItem($1) },
    ]

    private func run(_ parameters: ToolCall) async throws -> Reply {
        guard let tool = ToolCatalog.all().first(where: { $0.name == parameters.name }) else {
            throw ToolError.unknownTool(parameters.name)
        }
        let taken = (tool.inputSchema.objectValue?["properties"]?.objectValue ?? [:]).keys.sorted()
        if let stray = (parameters.arguments ?? [:]).keys.sorted().first(where: { !taken.contains($0) }) {
            throw ToolError.unknownArgument(name: stray, tool: tool.name, taken: taken)
        }
        let arguments = Arguments(parameters.arguments, access: access)
        let required = tool.inputSchema.objectValue?["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
        if let missing = required.first(where: { $0 != "confirm" && !arguments.has($0) }) { throw ToolError.missingArgument(missing) }
        if required.contains("confirm"), !(try arguments.bool("confirm")) {
            throw ToolError.confirmationRequired(tool: tool.name, acknowledges: ToolCatalog.acknowledgement(of: tool))
        }
        if parameters.name == "numbers_status" { return status() }
        let state = store.availability()
        guard !state.blocksCalls else { throw ToolError.notAvailable(state) }
        guard let handler = Self.handlers[parameters.name] else { throw ToolError.unknownTool(parameters.name) }
        return try await handler(self, arguments)
    }

    func status() -> Reply {
        let state = store.availability()
        let fields: [String: Value] = [
            "availability": .string(String(describing: state)), "message": .string(ToolError.availabilityMessage(state)),
            "binary": .string(Self.binaryPath),
            "limits": [
                "listRowsPerPage": .int(Configuration.defaultListLimit),
                "sheetsPerPage": .int(Configuration.defaultSheetLimit),
                "rangeRowsPerPage": .int(Configuration.defaultRowLimit),
                "mostCellsPerRead": .int(Configuration.maximumCellsPerRead),
                "mostCellsPerWrite": .int(Configuration.maximumCellsPerWrite),
                "cellTimeBudgetSeconds": .int(Configuration.cellBudgetSeconds),
                "longestResultCharacters": .int(ToolStandard.longestResult),
                "callDeadlineSeconds": .int(Int(timeout.components.seconds)),
            ],
        ]
        return Reply(text: Format.json(.object(fields)), objects: [], count: nil)
    }

    static var binaryPath: String {
        CommandLine.arguments.first.map { URL(fileURLWithPath: $0).standardizedFileURL.path } ?? "(unknown)"
    }

    func call(_ operation: StoreOperation, _ arguments: [String: Value] = [:]) async throws -> StoreResult {
        try await store.perform(operation, arguments)
    }

    func reply(_ result: StoreResult, notices: [String] = [], count: Int? = nil) -> Reply {
        Reply(
            text: ToolStandard.withNotices(notices, Format.json(result.value)), objects: result.objects,
            count: count ?? result.count)
    }

    func expectation(_ arguments: Arguments, as key: String = "expectedDocumentName") throws -> [String: Value] {
        guard arguments.has("expected_name") else { return [:] }
        return [key: .string(try arguments.requiredString("expected_name"))]
    }

    func documentAddress(_ arguments: Arguments, expecting key: String? = "expectedDocumentName") throws -> [String: Value] {
        var address: [String: Value] = ["id": .string(try arguments.requiredString("id"))]
        if let key { address.merge(try expectation(arguments, as: key)) { _, new in new } }
        return address
    }

    func sheetAddress(_ arguments: Arguments, expecting key: String? = "expectedDocumentName") throws -> [String: Value] {
        var address = try documentAddress(arguments, expecting: key)
        address["sheet"] = .int(try arguments.index("sheet"))
        return address
    }

    func tableAddress(_ arguments: Arguments, expecting key: String? = "expectedDocumentName") throws -> [String: Value] {
        var address = try sheetAddress(arguments, expecting: key)
        address["table"] = .int(try arguments.index("table"))
        return address
    }

    func requireNewFileInDownloads(_ path: String, argument: String) throws {
        guard access.isInside(path, of: access.downloads) else {
            let followed = FinderAlias.trail?.notices.isEmpty == false
            throw ToolError.folderNotPassedOn(argument: argument, path: followed ? nil : path, writing: true)
        }
    }

    func requireReadableFolder(_ path: String, argument: String) throws {
        guard access.readable.contains(where: { access.isInside(path, of: $0) }) else {
            throw ToolError.folderNotPassedOn(argument: argument, path: path, writing: false)
        }
    }

    func requireWritten(_ path: String, before: FileState?, changeRequired: Bool) throws {
        guard let after = try files.state(atPath: path) else {
            throw ToolError.notWritten(path: path, reason: "no file is there")
        }
        if changeRequired, let before, before == after {
            throw ToolError.notWritten(path: path, reason: "the file there did not change")
        }
    }

    func samePath(_ first: String, _ second: String) throws -> Bool {
        if let one = try files.state(atPath: first), let other = try files.state(atPath: second),
            let oneDevice = one.device, let otherDevice = other.device, let oneInode = one.inode, let otherInode = other.inode
        {
            return oneDevice == otherDevice && oneInode == otherInode
        }
        return URL(fileURLWithPath: first).standardizedFileURL.path == URL(fileURLWithPath: second).standardizedFileURL.path
    }
}
