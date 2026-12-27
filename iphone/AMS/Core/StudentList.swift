import Foundation

/// Reads a class list (name, enrolment number and, if present, roll number) from an Excel or CSV file.
struct StudentList {
    struct Row: Equatable {
        /// Empty if the file has no name for this student.
        var name: String
        var enrolment: String
        var roll: String
    }

    var rows: [Row] = []
    /// One message for each line that could not be used.
    var problems: [String] = []
    /// One message for each student that was read but is incomplete.
    var notes: [String] = []

    static func read(_ data: Data) throws -> StudentList {
        let start = Array(data.prefix(2))
        if start == [0x50, 0x4B] {
            let lists = try Xlsx.sheets(data).map { read(lines: $0) }
            return lists.first { !$0.rows.isEmpty } ?? lists.first ?? StudentList()
        }
        if start == [0xD0, 0xCF] {
            throw UserError("This is an old Excel file (.xls) or has a password. In Excel choose File > Save As > "
                + "Excel Workbook (.xlsx), then upload that file.")
        }
        let text = decode(data)
        return read(lines: Csv.parse(text, separator(of: text)))
    }

    static func read(lines: [[String]]) -> StudentList {
        var result = StudentList()
        var seen: Set<String> = []
        var columns = (name: 0, enrolment: 1, roll: -1)
        var start = 0
        // Class lists often have a title above the headings.
        for i in 0..<min(15, lines.count) {
            if let found = heading(lines[i]) {
                columns = found
                start = i + 1
                break
            }
        }
        for i in start..<max(start, lines.count) {
            let line = lines[i]
            let name = cell(line, columns.name)
            let roll = cell(line, columns.roll)
            var enrolment = cell(line, columns.enrolment)
            if enrolment.isEmpty { enrolment = roll } // some students have no enrolment number yet
            let place = "Row \(i + 1): "
            if name.isEmpty && enrolment.isEmpty { continue } // blank, or for example a line of totals
            if enrolment.isEmpty {
                result.problems.append(place + "no enrolment or roll number for " + name)
            } else if enrolment.fits("\\d(\\.\\d+)?[eE]\\+\\d+") {
                result.problems.append(place + "Excel shortened the number to \(enrolment). "
                    + "Format the column as Text or Number and save again")
            } else if !seen.insert(Student.key(enrolment)).inserted {
                result.problems.append(place + "number \(enrolment) is in the file twice")
            } else {
                result.rows.append(Row(name: name, enrolment: enrolment, roll: roll))
                if name.isEmpty { result.notes.append(place + "no name for " + enrolment) }
            }
        }
        return result
    }

    private static func heading(_ line: [String]) -> (name: Int, enrolment: Int, roll: Int)? {
        var name = -1
        var enrolment = -1
        var roll = -1
        for i in line.indices {
            let h = cell(line, i).lowercased().replacing(pattern: "[^a-z]+", with: " ").trimmed
            if roll < 0 && h.fits("(.* )?roll( .*)?") {
                roll = i
            } else if enrolment < 0 && h.fits("(.* )?(id|ids|enrol\\w*|reg|registration)( .*)?") {
                enrolment = i
            } else if name < 0 && h.fits("(.* )?(name|names|student|students)") {
                name = i
            }
        }
        if enrolment < 0 { enrolment = roll }
        return name >= 0 && enrolment >= 0 ? (name, enrolment, roll) : nil
    }

    private static func cell(_ line: [String], _ column: Int) -> String {
        guard line.indices.contains(column) else { return "" }
        var v = line[column].replacingOccurrences(of: "\u{00A0}", with: " ").trimmed
        // Undo the ="00123" form that the CSV of the Android app uses to protect numbers from Excel.
        if v.count >= 3 && v.hasPrefix("=\"") && v.hasSuffix("\"") {
            v = String(v.dropFirst(2).dropLast()).replacingOccurrences(of: "\"\"", with: "\"")
        }
        return v.replacing(pattern: "\\s+", with: " ").trimmed
    }

    private static func decode(_ data: Data) -> String {
        let b = [UInt8](data.prefix(3))
        if b.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: data.dropFirst(3), as: UTF8.self) }
        if b.starts(with: [0xFF, 0xFE]) { return String(data: Data(data.dropFirst(2)), encoding: .utf16LittleEndian) ?? "" }
        if b.starts(with: [0xFE, 0xFF]) { return String(data: Data(data.dropFirst(2)), encoding: .utf16BigEndian) ?? "" }
        // Excel's plain "CSV" option uses the Windows code page.
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)
    }

    /// Excel uses ; or tab instead of a comma in some regions. The first line with text decides.
    private static func separator(of text: String) -> Character {
        guard let line = text.components(separatedBy: .newlines).first(where: { !$0.trimmed.isEmpty }) else { return "," }
        var best: Character = ","
        var most = 0
        for c in [Character(","), Character(";"), Character("\t")] {
            let n = Csv.parse(line, c).first?.count ?? 0
            if n > most {
                most = n
                best = c
            }
        }
        return best
    }
}

enum Csv {
    /// Understands quoted fields with commas, quotes and line breaks.
    static func parse(_ text: String, _ separator: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        let c = Array(text)
        var i = 0
        while i < c.count {
            if quoted {
                if c[i] != "\"" {
                    field.append(c[i])
                } else if i + 1 < c.count && c[i + 1] == "\"" {
                    field.append("\"")
                    i += 1
                } else {
                    quoted = false
                }
            } else if c[i] == "\"" && field.trimmed.isEmpty {
                field = ""
                quoted = true
            } else if c[i] == separator {
                row.append(field)
                field = ""
            } else if c[i].isNewline { // Swift counts a Windows line end as one character
                row.append(field)
                field = ""
                rows.append(row)
                row = []
            } else {
                field.append(c[i])
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}

/// Reads the cell texts of an Excel workbook (.xlsx).
enum Xlsx {
    private static let maxRows = 5000
    private static let maxColumns = 200

    /// All sheets in the order Excel shows them. Row 1 of a sheet is item 0.
    static func sheets(_ data: Data) throws -> [[[String]]] {
        do {
            let parts = try Zip.unpack(data, limit: 20_000_000) {
                $0.fits("xl/(workbook|sharedStrings|worksheets/[^/]+)\\.xml|xl/_rels/workbook\\.xml\\.rels")
            }
            var shared: [String] = []
            if let strings = parts["xl/sharedStrings.xml"] {
                shared = try XMLNode.parse(strings).all("si").map { text($0) }
            }
            guard let links = parts["xl/_rels/workbook.xml.rels"], let book = parts["xl/workbook.xml"] else { throw Zip.Damaged() }
            var targets: [String: String] = [:]
            for r in try XMLNode.parse(links).all("Relationship") {
                let target = r.attributes["Target"] ?? ""
                targets[r.attributes["Id"] ?? ""] = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
            }
            var sheets: [[[String]]] = []
            for list in try XMLNode.parse(book).all("sheets") {
                for sheet in list.all("sheet") {
                    let link = sheet.attributes.first { $0.key.hasSuffix(":id") }?.value ?? ""
                    if let name = targets[link], let part = parts[name] {
                        sheets.append(try rows(XMLNode.parse(part), shared))
                    }
                }
            }
            return sheets
        } catch {
            throw UserError("This Excel file could not be read. Open it in Excel, save it again as Excel Workbook (.xlsx) "
                + "without a password, and try again.")
        }
    }

    private static func rows(_ sheet: XMLNode, _ shared: [String]) throws -> [[String]] {
        var rows: [[String]] = []
        for r in sheet.all("sheetData").flatMap({ $0.all("row") }) {
            let index = r.attributes["r"].flatMap { Int($0) }.map { $0 - 1 } ?? rows.count
            if index < 0 { throw Zip.Damaged() }
            if index >= maxRows { break }
            while rows.count <= index { rows.append([]) }
            for c in r.all("c") {
                let column = c.attributes["r"].map { columnOf($0) } ?? rows[index].count
                if column < 0 || column >= maxColumns { break }
                while rows[index].count <= column { rows[index].append("") }
                rows[index][column] = try value(c, shared)
            }
        }
        return rows
    }

    private static func columnOf(_ ref: String) -> Int {
        var n = 0
        for u in ref.uppercased().unicodeScalars {
            guard (65...90).contains(u.value), n < 100_000 else { break }
            n = n * 26 + Int(u.value) - 64
        }
        return n - 1
    }

    private static func value(_ cell: XMLNode, _ shared: [String]) throws -> String {
        let type = cell.attributes["t"] ?? ""
        if type == "inlineStr" { return text(cell) }
        guard let raw = cell.all("v").first?.text, type != "e" else { return "" }
        if type == "s" {
            guard let n = Int(raw.trimmed), shared.indices.contains(n) else { throw Zip.Damaged() }
            return shared[n]
        }
        if ["str", "b", "d"].contains(type) || raw.trimmed.isEmpty { return raw }
        // Excel stores a long number as 2.0210000123E10; show it in full.
        guard let n = Decimal(string: raw.trimmed, locale: Locale(identifier: "en_US_POSIX")) else { return raw }
        return NSDecimalNumber(decimal: n).description(withLocale: Locale(identifier: "en_US_POSIX"))
    }

    /// All text inside, joined; a cell can hold several differently formatted pieces.
    private static func text(_ node: XMLNode) -> String {
        node.children.reduce("") { all, n in
            n.name == "rPh" ? all : all + (n.name == "t" ? n.text : text(n))
        }
    }
}
