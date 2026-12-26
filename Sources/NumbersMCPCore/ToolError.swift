import Foundation

public enum ToolError: Error, Equatable {
    case notAvailable(NumbersAvailability)
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case notFound(identifier: String)
    case nameMismatch(subject: String, expected: String, present: String)
    case templateNotFound(identifiers: [String])
    case unreadablePath(path: String, code: Int32)
    case folderNotPassedOn(argument: String, path: String?, writing: Bool)
    case numbersCouldNotWrite(number: Int, path: String)
    case noSuch(thing: String, number: Int, existing: Int)
    case confirmationRequired(tool: String, acknowledges: String)
    case alreadyExists(path: String)
    case notWritten(path: String, reason: String)
    case openUnanswered(seconds: Int)
    case unknownTool(String)
    case unknownArgument(name: String, tool: String, taken: [String])
    case timedOut(seconds: Int, changes: Bool)
    case numbersFailure(String)
    case aliasNotFollowed(FinderAlias.Problem)

    static let candidateCount = 8
    public static let numbersTextWidth = 500

    public init(_ failure: EventFailure) {
        let detail = failure.message.map { ": " + String($0.prefix(Self.numbersTextWidth)) } ?? ""
        self = .numbersFailure("Numbers did not carry out an Apple event (error \(failure.number))\(detail)")
    }

    public var message: String {
        switch self {
        case .notAvailable(let state):
            return Self.availabilityMessage(state)

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(name)' is not valid: \(reason)"

        case .notFound(let identifier):
            return """
                No open document has the id '\(ToolStandard.echo(identifier))'. Numbers only knows the documents open \
                right now, and a document's id can change while it stays open, right after a save for one. Call \
                numbers_list_documents again, or numbers_open_document for a file that is not open.
                """

        case .nameMismatch(let subject, let expected, let present):
            return "\(subject) is named '\(ToolStandard.echo(present))', not '\(ToolStandard.echo(expected))'. Nothing was changed."

        case .templateNotFound(let identifiers):
            let shown = identifiers.prefix(Self.candidateCount).joined(separator: ", ")
            let others = identifiers.count - min(identifiers.count, Self.candidateCount)
            return """
                No installed template has that id. Ids come from numbers_list_templates; leave \
                'documentTemplate' out for the default document.

                Some installed templates, id and name: \(shown)\(others > 0 ? ", and \(others) others" : "").
                """

        case .unreadablePath(let path, let code):
            return """
                macOS did not let this server look at '\(ToolStandard.echo(path))' (error \(code)), so whether a file \
                is there was not verified. Nothing was changed.
                """

        case .folderNotPassedOn(let argument, let path, let writing):
            let got = path.map { "Got '\(ToolStandard.echo($0))'. " } ?? ""
            return writing
                ? """
                '\(argument)' must be a new file in ~/Downloads, such as "~/Downloads/Budget.pdf": Numbers can write only where this \
                server can pass its access on, and macOS lets it pass on ~/Downloads only. \(got)\
                Nothing was sent to Numbers.
                """
                : """
                '\(argument)' must be in ~/Desktop, ~/Documents, ~/Downloads or ~/Code: Numbers can read only where this server \
                can pass its access on. \(got)Nothing was sent to Numbers.
                """

        case .numbersCouldNotWrite(let number, let path):
            return """
                Numbers could not write '\(ToolStandard.echo(path))' (error \(number)) and no file was made. Numbers may now be showing \
                an alert, such as "The document could not be autosaved", that someone has to dismiss with OK before it \
                answers again. Then choose a new file name in ~/Downloads where nothing exists, and try again.
                """

        case .noSuch(let thing, let number, let existing):
            return existing == 0
                ? "There is no \(thing) \(number): the container holds none."
                : "There is no \(thing) \(number): the container holds \(existing), numbered from 1."

        case .confirmationRequired(let tool, let acknowledges):
            return "\(tool) requires confirm=true, which acknowledges that \(acknowledges). Nothing was changed."

        case .alreadyExists(let path):
            return """
                '\(ToolStandard.echo(path))' already exists, and this server never overwrites a \
                file. Choose a path where nothing is.
                """

        case .notWritten(let path, let reason):
            return """
                Numbers reported no error, but '\(ToolStandard.echo(path))' was not written: \
                \(reason). Numbers can report a save or an export done while writing nothing.
                """

        case .openUnanswered(let seconds):
            return """
                Numbers did not finish opening the file within \(seconds) seconds, so this call \
                stopped waiting. If the file is password protected, Numbers shows its own prompt and \
                waits for someone at the keyboard; this server cannot answer it. The file may still \
                open once it is answered: call numbers_list_documents before opening it again.
                """

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .unknownArgument(let name, let tool, let taken):
            let list = taken.isEmpty ? "It takes no arguments." : "It takes: \(taken.joined(separator: ", "))."
            return "'\(ToolStandard.echo(name))' is not an argument of \(tool). \(list)"

        case .timedOut(let seconds, let changes):
            let cause = "The call did not finish within \(seconds) seconds and was abandoned. Numbers may be busy or showing a dialog that waits for someone at the keyboard."
            return changes
                ? cause + " An Apple event already sent cannot be recalled, so the change may still take effect: read it back before repeating it."
                : cause + " A read changes nothing; narrow the range or the page and try again."

        case .aliasNotFollowed(let problem):
            return problem.localizedDescription

        case .numbersFailure(let detail):
            return detail
        }
    }

    static func availabilityMessage(_ state: NumbersAvailability) -> String {
        switch state {
        case .ready:
            return "Numbers is running and automation is permitted."
        case .notInstalled:
            return "Numbers was not found on this Mac. This server drives the Numbers app through Apple events."
        case .notRunning:
            return "Numbers is not running, and this server never launches it. If the tool workspace_open_application is available, call it with bundleIdentifier com.apple.Numbers and repeat this call; otherwise ask the person to open Numbers."
        case .consentNotGranted:
            return """
                Automation permission for Numbers has not been granted yet. macOS asks the first \
                time this server sends an Apple event: approve "apple-numbers-mcp wants to \
                control Numbers" (the app may show as "Numbers Creator Studio").
                """
        case .automationDenied:
            return """
                Automation permission for Numbers is denied. Grant it in System Settings → \
                Privacy & Security → Automation → apple-numbers-mcp → enable Numbers, then restart \
                Claude Desktop.
                """
        }
    }
}
