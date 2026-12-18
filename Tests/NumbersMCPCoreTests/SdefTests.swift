import Foundation
import Testing

@testable import NumbersMCPCore

@Suite("The dictionary of the installed Numbers", .enabled(if: SdefModel.locate() != nil, "Numbers is not installed here"))
struct SdefTests {

    private static let model: SdefModel? = {
        guard let url = SdefModel.locate() else { return nil }
        return try? SdefModel.load(url)
    }()

    private func dictionary() throws -> SdefModel {
        try #require(Self.model, "the scripting dictionary of Numbers could not be read")
    }

    private func normalized(_ name: String) -> String { SdefModel.normalized(name) }

    @Test("Every class this server names has the four-character code the dictionary gives it")
    func classCodes() throws {
        let sdef = try dictionary()
        var named = NumbersTerms.classes
        named += ItemClass.allCases.map { ($0.rawValue, $0.code) }
        for (name, code) in named where name != "application" && name != "document" && name != "window" {
            #expect(sdef.classes[name]?.code == code.description, "class \(name)")
        }
        for name in ["application", "document", "window"] { #expect(sdef.classes[name] != nil, "class \(name)") }
    }

    private func kindMatches(_ definition: PropertyDefinition, _ types: [String]) -> Bool {
        switch definition.kind {
        case .integer: return types == ["integer"]
        case .real: return types == ["real"]
        case .boolean: return types == ["boolean"]
        case .text: return types == ["text"]
        case .richText: return types == ["rich text"]
        case .point: return types == ["point"]
        case .color: return types == ["color"]
        case .file: return types == ["file"]
        case .fileOrText: return Set(types) == ["file", "text"]
        case .rectangle: return types == ["rectangle"]
        case .value: return types.contains("number") && types.contains("text") && types.contains("date") && types.contains("boolean")
        case .choice(let enumeration): return types.contains(enumeration.sdefName)
        }
    }

    @Test("Every property is on its class with its code, its type and its access exactly as the dictionary has them")
    func properties() throws {
        let sdef = try dictionary()
        var checked = 0
        for (owner, definitions) in NumbersTerms.propertyTerms {
            for definition in definitions {
                guard let found = sdef.property(definition.name, of: owner) else {
                    Issue.record("\(owner) has no property \(definition.name) in the dictionary")
                    continue
                }
                checked += 1
                #expect(found.code == definition.code.description, "\(owner).\(definition.name): code")
                #expect(!found.readOnly == definition.writable, "\(owner).\(definition.name): writable")
                #expect(kindMatches(definition, found.types), "\(owner).\(definition.name): type \(found.types)")
            }
        }
        #expect(checked > 60)
    }

    @Test("Every property that holds another object names the class and the access the dictionary has")
    func references() throws {
        let sdef = try dictionary()
        for (owner, term) in NumbersTerms.references {
            let found = try #require(sdef.property(term.name, of: owner), "\(owner).\(term.name)")
            #expect(found.code == term.code.description, "\(owner).\(term.name): code")
            #expect(found.types == [term.target], "\(owner).\(term.name): type")
            #expect(!found.readOnly == term.writable, "\(owner).\(term.name): writable")
        }
    }

    @Test("Every element this server reaches through a container is an element of that container in the dictionary")
    func elements() throws {
        let sdef = try dictionary()
        for (owner, element) in NumbersTerms.elementTerms where sdef.classes[owner] != nil && owner != "application" {
            #expect(sdef.holdsElement(element, in: owner), "\(owner) has no element \(element)")
        }
    }

    @Test("Every command is in the dictionary with its event class, event id and each parameter's code")
    func commands() throws {
        let sdef = try dictionary()
        for command in NumbersTerms.Commands.all {
            let code = command.eventClass.description + command.eventID.description
            let matches = sdef.commands.filter { $0.name == command.name }
            if command.name == "get" {
                #expect(matches.isEmpty && code == "coregetd")
                #expect(command.parameter("as").description == "rtyp")
                continue
            }
            #expect(!matches.isEmpty, "no command \(command.name)")
            #expect(matches.allSatisfy { $0.code == code }, "command \(command.name): \(code)")
            for (name, parameterCode) in command.parameters {
                #expect(
                    matches.contains { $0.parameters.contains { $0.name == name && $0.code == parameterCode.description } },
                    "command \(command.name) parameter \(name)")
            }
        }
    }

    @Test("Every enumeration is in the dictionary, and each case has the code and name it has there")
    func enumerations() throws {
        let sdef = try dictionary()
        for enumeration in NumbersTerms.enumerations {
            let found = try #require(sdef.enumerations[enumeration.sdefName], "\(enumeration.sdefName)")
            for (name, code) in enumeration.cases {
                let match = found.cases.first { $0.name == name }
                #expect(match?.code == code.description, "\(enumeration.sdefName).\(name)")
            }
        }
    }

    @Test("Every record sent to Numbers has the code and the field codes the dictionary gives it")
    func records() throws {
        let sdef = try dictionary()
        for record in NumbersTerms.records {
            let found = try #require(sdef.records[record.name], "\(record.name)")
            #expect(found.code == record.code.description, "\(record.name)")
            for (name, code) in record.fields {
                #expect(found.fields.contains { $0.name == name && $0.code == code.description }, "\(record.name).\(name)")
            }
        }
    }

    @Test("The classes of items this server makes are the ones whose dictionary says a sheet can hold them")
    func creatableClasses() throws {
        let sdef = try dictionary()
        for itemClass in ItemClass.creatable {
            #expect(sdef.holdsElement(itemClass.rawValue, in: "sheet"), "\(itemClass.rawValue)")
        }
    }
}
