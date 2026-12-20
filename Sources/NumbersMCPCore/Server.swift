import Foundation

public enum NumbersMCPServer {

    public static let name = "apple-numbers-mcp"
    public static let version = "2.0.1"

    public static func run(store: (any NumbersStore)? = nil) async {
        let store = store ?? EventNumbersStore()
        Diagnostics.started(version: version)
        await serveStandardStreams(handler: handler(tools: NumbersTools(store: store), log: CallLog(server: name).append))
    }

    public static func handler(tools: NumbersTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
