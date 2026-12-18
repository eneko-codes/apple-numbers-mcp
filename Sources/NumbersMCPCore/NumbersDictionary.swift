import Foundation

public struct Enumeration: Sendable {
    public let sdefName: String
    public let cases: [(name: String, code: Code)]

    public var names: [String] { cases.map(\.name) }

    public func code(for name: String) -> Code? {
        cases.first { $0.name == name }?.code
    }

    public func name(for code: Code) -> String? {
        cases.first { $0.code == code }?.name
    }

    public func code(named name: String) -> Code {
        guard let code = code(for: name) else {
            preconditionFailure("the enumeration '\(sdefName)' has no case '\(name)'")
        }
        return code
    }
}

public enum Kind: Sendable {
    case integer
    case real
    case boolean
    case text
    case point
    case color
    case richText
    case file
    case fileOrText
    case rectangle
    case value
    case choice(Enumeration)
}

public struct PropertyDefinition: Sendable {
    public let name: String
    public let code: Code
    public let kind: Kind
    public let writable: Bool

    init(_ name: String, _ code: Code, _ kind: Kind, writable: Bool = true) {
        self.name = name
        self.code = code
        self.kind = kind
        self.writable = writable
    }

    var isRichText: Bool {
        if case .richText = kind { return true }
        return false
    }
}

public struct ReferenceTerm: Sendable {
    public let name: String
    public let code: Code
    public let target: String
    public let writable: Bool

    init(_ name: String, _ code: Code, to target: String, writable: Bool = false) {
        self.name = name
        self.code = code
        self.target = target
        self.writable = writable
    }
}

public struct CommandTerm: Sendable {
    public let name: String
    public let eventClass: Code
    public let eventID: Code
    public let parameters: [String: Code]

    init(_ name: String, _ eventClass: Code, _ eventID: Code, parameters: [String: Code] = [:]) {
        self.name = name
        self.eventClass = eventClass
        self.eventID = eventID
        self.parameters = parameters
    }

    public func parameter(_ parameterName: String) -> Code {
        guard let code = parameters[parameterName] else {
            preconditionFailure("the command '\(name)' has no parameter '\(parameterName)'")
        }
        return code
    }

    public func event(
        direct: EventValue? = nil, _ fields: [(String, EventValue)] = [], subject: Specifier? = nil
    ) -> ScriptEvent {
        ScriptEvent(
            eventClass, eventID, direct: direct, fields.map { RecordField(parameter($0.0), $0.1) }, subject: subject)
    }
}

public struct RecordTerm: Sendable {
    public let name: String
    public let code: Code
    public let fields: [String: Code]

    public func field(_ fieldName: String) -> Code {
        guard let code = fields[fieldName] else {
            preconditionFailure("the record '\(name)' has no field '\(fieldName)'")
        }
        return code
    }
}

public enum NumbersTerms {

    static let application = Code("capp")
    static let document = Code("docu")
    static let window = Code("cwin")
    static let template = Code("tmpl")
    static let sheet = Code("NmSh")
    static let item = Code("fmti")
    static let container = Code("iwkc")
    static let table = Code("NmTb")
    static let row = Code("NMRw")
    static let column = Code("NMCo")
    static let cell = Code("NmCl")
    static let range = Code("NmCR")

    static let classes: [(name: String, code: Code)] = [
        ("application", application), ("document", document), ("window", window), ("template", template),
        ("sheet", sheet), ("iWork item", item), ("iWork container", container), ("table", table),
        ("row", row), ("column", column), ("cell", cell), ("range", range),
    ]

    static let coreSuite = Code("core")
    static let standardSuite = Code("aevt")
    static let iWorkSuite = Code("NmTb")
    static let iWorkEditingSuite = Code("NMTb")
    static let numbersSuite = Code("Nmst")
    static let unicodeText = Code("utxt")

    enum Commands {
        static let get = CommandTerm("get", coreSuite, "getd", parameters: ["as": "rtyp"])
        static let set = CommandTerm("set", coreSuite, "setd", parameters: ["to": "data"])
        static let delete = CommandTerm("delete", coreSuite, "delo")
        static let count = CommandTerm("count", coreSuite, "cnte", parameters: ["each": "kocl"])
        static let make = CommandTerm(
            "make", coreSuite, "crel",
            parameters: ["new": "kocl", "at": "insh", "with data": "data", "with properties": "prdt"])
        static let open = CommandTerm("open", standardSuite, "odoc")
        static let print = CommandTerm(
            "print", standardSuite, "pdoc", parameters: ["with properties": "prdt", "print dialog": "pdlg"])
        static let close = CommandTerm("close", coreSuite, "clos", parameters: ["saving": "savo", "saving in": "kfil"])
        static let save = CommandTerm("save", coreSuite, "save", parameters: ["in": "kfil", "as": "fltp"])
        static let export = CommandTerm(
            "export", numbersSuite, "expo", parameters: ["to": "pfil", "as": "exft", "with properties": "expr"])
        static let setPassword = CommandTerm(
            "set password", iWorkSuite, "Pset",
            parameters: ["to": "Pdoc", "hint": "Phin", "saving in keychain": "Pkch"])
        static let removePassword = CommandTerm("remove password", iWorkSuite, "Pdel", parameters: ["from": "Pdoc"])
        static let clear = CommandTerm("clear", iWorkSuite, "CLR ")
        static let merge = CommandTerm("merge", iWorkEditingSuite, "MRGE")
        static let unmerge = CommandTerm("unmerge", iWorkSuite, "SpUm")
        static let sort = CommandTerm(
            "sort", iWorkSuite, "SORT", parameters: ["by": "NMsb", "direction": "NMsd", "in rows": "NMCr"])
        static let transpose = CommandTerm("transpose", iWorkSuite, "XPOS")
        static let addRowAbove = CommandTerm("add row above", iWorkEditingSuite, "ARab")
        static let addRowBelow = CommandTerm("add row below", iWorkEditingSuite, "ARaf")
        static let addColumnBefore = CommandTerm("add column before", iWorkEditingSuite, "ACbf")
        static let addColumnAfter = CommandTerm("add column after", iWorkEditingSuite, "ACaf")
        static let remove = CommandTerm("remove", iWorkSuite, "DLT ")

        static let all = [
            get, set, delete, count, make, open, print, close, save, export, setPassword, removePassword,
            clear, merge, unmerge, sort, transpose, addRowAbove, addRowBelow, addColumnBefore, addColumnAfter,
            remove,
        ]
    }

    static let exportOptions = RecordTerm(
        name: "export options", code: "Nxop",
        fields: [
            "exclude summary worksheet": "NxES", "password": "NxPW", "password hint": "NxPH",
            "image quality": "NxPI", "include comments": "NxRC",
        ])
    static let printSettings = RecordTerm(
        name: "print settings", code: "pset",
        fields: ["copies": "lwcp", "starting page": "lwfp", "ending page": "lwlp"])
    static let records = [exportOptions, printSettings]

    static func enumeration(_ sdef: String, _ cases: [(String, Code)]) -> Enumeration {
        Enumeration(sdefName: sdef, cases: cases.map { (name: $0.0, code: $0.1) })
    }

    static let saveOptions = enumeration("save options", [("yes", "yes "), ("no", "no  ")])
    static let exportFormats = enumeration(
        "export format", [("PDF", "Npdf"), ("Microsoft Excel", "Nexl"), ("CSV", "Ncsv"), ("Numbers 09", "Nnmb")])
    static let imageQualities = enumeration("image quality", [("Good", "KnP0"), ("Better", "KnP1"), ("Best", "KnP2")])
    static let sortDirections = enumeration("NMSD", [("ascending", "ascn"), ("descending", "dscn")])
    static let horizontalAlignments = enumeration(
        "tAHT", [("auto align", "aaut"), ("center", "actr"), ("justify", "ajst"), ("left", "alft"), ("right", "arit")])
    static let verticalAlignments = enumeration("tAVT", [("bottom", "avbt"), ("center", "actr"), ("top", "avtp")])
    static let cellFormats = enumeration(
        "NMCT",
        [
            ("automatic", "faut"), ("checkbox", "fcch"), ("currency", "fcur"), ("date and time", "fdtm"),
            ("fraction", "ffra"), ("number", "nmbr"), ("percent", "fper"), ("pop up menu", "fcpp"),
            ("scientific", "fsci"), ("slider", "fcsl"), ("stepper", "fcst"), ("text", "ctxt"),
            ("duration", "fdur"), ("rating", "frat"), ("numeral system", "fcns"),
        ])
    static let fillOptions = enumeration(
        "item fill options",
        [
            ("no fill", "fino"), ("color fill", "fico"), ("gradient fill", "figr"),
            ("advanced gradient fill", "fiag"), ("image fill", "fiim"), ("advanced image fill", "fiai"),
        ])
    static let repetitionMethods = enumeration(
        "playback repetition method", [("none", "mvrn"), ("loop", "mvlp"), ("loop back and forth", "mvbf")])
    static let enumerations = [
        saveOptions, exportFormats, imageQualities, sortDirections, horizontalAlignments, verticalAlignments,
        cellFormats, fillOptions, repetitionMethods,
    ]

    static let identifier = Code("ID  ")
    static let name = Code("pnam")

    static let documentProperties: [PropertyDefinition] = [
        PropertyDefinition("id", "ID  ", .text, writable: false),
        PropertyDefinition("name", "pnam", .text, writable: false),
        PropertyDefinition("modified", "imod", .boolean, writable: false),
        PropertyDefinition("file", "file", .file, writable: false),
        PropertyDefinition("passwordProtected", "pwpt", .boolean, writable: false),
    ]
    static let modified = documentProperties[2].code
    static let file = documentProperties[3].code
    static let passwordProtected = documentProperties[4].code

    static let documentTemplate = ReferenceTerm("documentTemplate", "Tmpl", to: "template")
    static let activeSheet = ReferenceTerm("activeSheet", "NmAS", to: "sheet", writable: true)
    static let windowDocument = ReferenceTerm("document", "docu", to: "document")
    static let tableCellRange = ReferenceTerm("cellRange", "NMTc", to: "range")
    static let tableSelectionRange = ReferenceTerm("selectionRange", "NMTs", to: "range", writable: true)
    static let references: [(owner: String, term: ReferenceTerm)] = [
        ("document", documentTemplate), ("document", activeSheet), ("window", windowDocument),
        ("table", tableCellRange), ("table", tableSelectionRange),
    ]

    static let templateProperties: [PropertyDefinition] = [
        PropertyDefinition("id", "ID  ", .text, writable: false),
        PropertyDefinition("name", "pnam", .text, writable: false),
    ]

    static let windowProperties: [PropertyDefinition] = [
        PropertyDefinition("id", "ID  ", .integer, writable: false),
        PropertyDefinition("name", "pnam", .text, writable: false),
        PropertyDefinition("index", "pidx", .integer),
        PropertyDefinition("bounds", "pbnd", .rectangle),
        PropertyDefinition("closeable", "hclb", .boolean, writable: false),
        PropertyDefinition("miniaturizable", "ismn", .boolean, writable: false),
        PropertyDefinition("miniaturized", "pmnd", .boolean),
        PropertyDefinition("resizable", "prsz", .boolean, writable: false),
        PropertyDefinition("visible", "pvis", .boolean),
        PropertyDefinition("zoomable", "iszm", .boolean, writable: false),
        PropertyDefinition("zoomed", "pzum", .boolean),
    ]

    static let sheetProperties: [PropertyDefinition] = [PropertyDefinition("name", "pnam", .text)]

    static let tableProperties: [PropertyDefinition] = [
        PropertyDefinition("name", "pnam", .text),
        PropertyDefinition("rowCount", "NmTr", .integer),
        PropertyDefinition("columnCount", "NmTc", .integer),
        PropertyDefinition("headerRowCount", "NmHr", .integer),
        PropertyDefinition("headerColumnCount", "NmHC", .integer),
        PropertyDefinition("footerRowCount", "NmFr", .integer),
        PropertyDefinition("filtered", "NMTf", .boolean),
        PropertyDefinition("headerRowsFrozen", "NmFH", .boolean),
        PropertyDefinition("headerColumnsFrozen", "NmFC", .boolean),
    ]

    static let itemFrameProperties: [PropertyDefinition] = [
        PropertyDefinition("height", "sith", .integer),
        PropertyDefinition("locked", "pLck", .boolean),
        PropertyDefinition("position", "sipo", .point),
        PropertyDefinition("width", "sitw", .integer),
    ]

    static let rangeFormatting: [PropertyDefinition] = [
        PropertyDefinition("fontName", "NMfn", .text),
        PropertyDefinition("fontSize", "NMfs", .real),
        PropertyDefinition("format", "NMCT", .choice(cellFormats)),
        PropertyDefinition("alignment", "texA", .choice(horizontalAlignments)),
        PropertyDefinition("textColor", "texC", .color),
        PropertyDefinition("textWrap", "wrap", .boolean),
        PropertyDefinition("backgroundColor", "ceBC", .color),
        PropertyDefinition("verticalAlignment", "txVA", .choice(verticalAlignments)),
        PropertyDefinition("name", "pnam", .text, writable: false),
    ]

    static let cellValue = PropertyDefinition("value", "NMCv", .value)
    static let formattedValue = PropertyDefinition("formattedValue", "NMfv", .text, writable: false)
    static let formula = PropertyDefinition("formula", "NMCf", .text, writable: false)
    static let cellProperties = [cellValue, formattedValue, formula]
    static let rowHeight = PropertyDefinition("height", "sith", .real)
    static let columnWidth = PropertyDefinition("width", "sitw", .real)

    static let rotation = PropertyDefinition("rotation", "siro", .integer)
    static let opacity = PropertyDefinition("opacity", "pSOp", .integer)
    static let reflectionShowing = PropertyDefinition("reflectionShowing", "sirs", .boolean)
    static let reflectionValue = PropertyDefinition("reflectionValue", "sirv", .integer)
    static let objectText = PropertyDefinition("objectText", "pDTx", .richText)
    static let backgroundFillType = PropertyDefinition("backgroundFillType", "bkft", .choice(fillOptions), writable: false)
    static let startPoint = PropertyDefinition("startPoint", "lnsp", .point)
    static let endPoint = PropertyDefinition("endPoint", "lnep", .point)
    static let imageDescription = PropertyDefinition("description", "dscr", .text)
    static let imageFile = PropertyDefinition("file", "file", .file, writable: false)
    static let fileName = PropertyDefinition("fileName", "atfn", .fileOrText)
    static let movieVolume = PropertyDefinition("movieVolume", "mvol", .integer)
    static let clipVolume = PropertyDefinition("clipVolume", "avol", .integer)
    static let repetitionMethod = PropertyDefinition("repetitionMethod", "mvrp", .choice(repetitionMethods))

    static let itemProperties: [PropertyDefinition] =
        itemFrameProperties + [
            rotation, opacity, reflectionShowing, reflectionValue, objectText, backgroundFillType, startPoint,
            endPoint, imageDescription, imageFile, fileName, movieVolume, clipVolume, repetitionMethod,
        ]

    static let propertyTerms: [(owner: String, definitions: [PropertyDefinition])] = [
        ("document", documentProperties),
        ("window", windowProperties),
        ("template", templateProperties),
        ("sheet", sheetProperties),
        ("table", tableProperties),
        ("iWork item", itemFrameProperties),
        ("range", rangeFormatting),
        ("cell", cellProperties),
        ("row", [rowHeight]),
        ("column", [columnWidth]),
        ("shape", [rotation, opacity, reflectionShowing, reflectionValue, objectText, backgroundFillType]),
        ("text item", [rotation, opacity, reflectionShowing, reflectionValue, objectText, backgroundFillType]),
        ("line", [rotation, reflectionShowing, reflectionValue, startPoint, endPoint]),
        ("image", [rotation, opacity, reflectionShowing, reflectionValue, imageDescription, imageFile, fileName]),
        ("movie", [rotation, opacity, reflectionShowing, reflectionValue, fileName, movieVolume, repetitionMethod]),
        ("audio clip", [fileName, clipVolume, repetitionMethod]),
        ("group", [rotation]),
    ]

    static let elementTerms: [(owner: String, element: String)] = [
        ("application", "document"), ("application", "template"), ("application", "window"),
        ("document", "sheet"), ("sheet", "table"), ("table", "cell"), ("table", "row"), ("table", "column"),
        ("table", "range"), ("range", "cell"), ("iWork container", "shape"), ("iWork container", "text item"),
        ("iWork container", "line"), ("iWork container", "image"), ("iWork container", "chart"),
        ("iWork container", "group"), ("iWork container", "movie"), ("iWork container", "audio clip"),
    ]
}

extension ItemClass {
    var code: Code {
        switch self {
        case .shape: return "sshp"
        case .textItem: return "shtx"
        case .line: return "iWln"
        case .image: return "imag"
        case .chart: return "shct"
        case .group: return "igrp"
        case .movie: return "shmv"
        case .audioClip: return "shau"
        }
    }
}
