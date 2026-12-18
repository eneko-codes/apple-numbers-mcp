import Foundation

public enum NumbersMCPServer {

    public static let name = "apple-numbers-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Access to the macOS Numbers app through Apple events, the only interface Numbers offers a \
        program. Numbers must be running; this server never launches it. The app may show as \
        "Numbers Creator Studio" in permission dialogs: the same app.

        Numbers has no library: it only knows the documents open right now. Start with \
        numbers_list_documents (open documents) or numbers_open_document (a file that is not open), \
        then numbers_list_sheets and numbers_list_tables for the numbers of sheets and tables, which \
        count from 1. Every result says which document, sheet and table, by name, it acted on. A tool \
        that closes, saves, prints, deletes, removes, clears, overwrites, merges, sorts or discards \
        content, or that sets or removes a password, also takes expected_name and confirm=true: the \
        document's name (the sheet's or the table's name when deleting one) and an acknowledgement. It \
        does nothing when the name differs.

        Rows and columns are counted from the table's first row and column, header rows and columns \
        included. Listings come a page at a time; the first lines of a result say what it left out and \
        the exact arguments for the rest. Each tool's own description states what it needs, returns \
        and refuses.

        What may be used at any moment is decided by the permission switches in the client, not by \
        this code.
        """

    public static func run(store: (any NumbersStore)? = nil) async {
        let store = store ?? EventNumbersStore()
        Diagnostics.started(version: version)
        await serveStandardStreams(handler: handler(tools: NumbersTools(store: store), log: CallLog(server: name).append))
    }

    public static func handler(tools: NumbersTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
