import Foundation

/// Text that is safe inside XML: control characters are not allowed there at all.
func xmlText(_ v: String) -> String {
    var out = ""
    for u in v.unicodeScalars {
        switch u.value {
        case 0x26: out += "&amp;"
        case 0x3C: out += "&lt;"
        case 0x3E: out += "&gt;"
        case 0x22: out += "&quot;"
        case 9, 10, 13, 0x20...0xFFFD, 0x10000...: out.unicodeScalars.append(u)
        default: break
        }
    }
    return out
}

/// Makes a real Excel workbook: for each section a sheet with one column per class and one for performance.
enum ExcelFile {
    // Positions in the cellXfs list of the styles.
    private static let plain = 0
    private static let bold = 1
    private static let center = 2
    private static let percent = 3
    private static let weekHead = 4
    /// Excel keeps what is typed, so that a long number is not shortened.
    private static let typed = 5
    /// The first class of a week, with a darker line on its left.
    private static let weekStart = 6
    private static let classHead = 7

    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let docRel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let package = "http://schemas.openxmlformats.org/package/2006/"
    static let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"

    private static let columnHeads = ["S.No.", "Student Name", "Enrolment No", "Roll No"]

    private static func border(_ left: String, _ color: String) -> String {
        var b = "<border>"
        for side in ["left", "right", "top", "bottom"] {
            let first = side == "left"
            b += "<\(side) style=\"\(first ? left : "thin")\"><color rgb=\"\(first ? color : "FFBFBFBF")\"/></\(side)>"
        }
        return b + "<diagonal/></border>"
    }

    private static func style(number: Int = 0, font: Int = 0, border: Int = 0, middle: Bool = false, wrap: Bool = false) -> String {
        var s = "<xf numFmtId=\"\(number)\" fontId=\"\(font)\" fillId=\"0\" borderId=\"\(border)\" xfId=\"0\""
        s += " applyNumberFormat=\"1\" applyFont=\"1\" applyBorder=\"1\""
        if !middle { return s + "/>" }
        s += " applyAlignment=\"1\"><alignment horizontal=\"center\""
        if wrap { s += " wrapText=\"1\"" }
        return s + "/></xf>"
    }

    private static let styles: String = {
        var s = xml + "<styleSheet xmlns=\"\(main)\"><numFmts count=\"1\"><numFmt numFmtId=\"164\" formatCode=\"0.0%\"/></numFmts>"
        s += "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>"
        s += "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>"
        s += "<borders count=\"3\"><border><left/><right/><top/><bottom/><diagonal/></border>"
        s += border("thin", "FFBFBFBF") + border("medium", "FF7F7F7F") + "</borders>"
        s += "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"8\">"
        s += style() + style(font: 1) + style(border: 1, middle: true) + style(number: 164)
        s += style(font: 1, border: 2, middle: true, wrap: true) + style(number: 49)
        s += style(border: 2, middle: true) + style(font: 1, border: 1, middle: true, wrap: true)
        return s + "</cellXfs></styleSheet>"
    }()

    // MARK: Workbooks

    /// All sections of a course; nil if it has no students.
    static func course(_ c: Course, teacher: String) -> Data? {
        let title = ([c.info.name] + c.info.details).joined(separator: "  ·  ")
        var sheets: [(name: String, xml: String)] = []
        for s in c.usedSections {
            sheets.append(("Section \(s)", attendanceSheet(title, teacher, s, c[s], c.info.perWeek)))
            if !c[s].markedWeeks.isEmpty { sheets.append(("Section \(s) Performance", performanceSheet(title, teacher, s, c[s]))) }
        }
        return sheets.isEmpty ? nil : workbook(sheets)
    }

    static func performance(_ c: Course, section: String, teacher: String) -> Data {
        let title = ([c.info.name] + c.info.details).joined(separator: "  ·  ")
        return workbook([("Section \(section) Performance", performanceSheet(title, teacher, section, c[section]))])
    }

    /// An empty class list for the teacher to fill in and upload.
    static func template() -> Data {
        var out = startSheet(split: "<pane ySplit=\"4\" topLeftCell=\"A5\" activePane=\"bottomLeft\" state=\"frozen\"/>",
                       widths: [(1, 1, 7), (2, 2, 20), (3, 3, 14), (4, 4, 40)])
        var help = Row(1)
        help.text("Class list of one section: one row for each student", bold)
        out += help.end
        help = Row(2)
        help.text("Each student needs a name and an Enrolment No or a Roll No (or both). Use one file for each section.", plain)
        out += help.end
        var head = Row(4)
        for h in ["S.No.", "Enrolment No", "Roll No", "Student Name"] { head.text(h, bold) }
        out += head.end
        for n in 1...60 {
            var row = Row(n + 4)
            row.number(String(n), plain)
            for _ in 0..<3 { row.empty(typed) }
            out += row.end
        }
        return workbook([("Class list", out + "</sheetData></worksheet>")])
    }

    private static func workbook(_ contents: [(name: String, xml: String)]) -> Data {
        var types = xml + "<Types xmlns=\"\(package)content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd"
            + ".openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            + type("/xl/workbook.xml", "sheet.main") + type("/xl/styles.xml", "styles")
        var rels = xml + "<Relationships xmlns=\"\(package)relationships\">" + relationship("rId0", "styles", "styles.xml")
        var list = ""
        var files: [(name: String, content: Data)] = []
        for (i, sheet) in contents.enumerated() {
            let n = i + 1
            let part = "worksheets/sheet\(n).xml"
            types += type("/xl/" + part, "worksheet")
            rels += relationship("rId\(n)", "worksheet", part)
            list += "<sheet name=\"\(xmlText(sheet.name))\" sheetId=\"\(n)\" r:id=\"rId\(n)\"/>"
            files.append(("xl/" + part, Data(sheet.xml.utf8)))
        }
        let root = xml + "<Relationships xmlns=\"\(package)relationships\">"
            + relationship("rId1", "officeDocument", "xl/workbook.xml") + "</Relationships>"
        let book = xml + "<workbook xmlns=\"\(main)\" xmlns:r=\"\(docRel)\"><sheets>\(list)</sheets></workbook>"
        files.insert(("[Content_Types].xml", Data((types + "</Types>").utf8)), at: 0)
        files.append(("_rels/.rels", Data(root.utf8)))
        files.append(("xl/workbook.xml", Data(book.utf8)))
        files.append(("xl/_rels/workbook.xml.rels", Data((rels + "</Relationships>").utf8)))
        files.append(("xl/styles.xml", Data(styles.utf8)))
        return Zip.pack(files)
    }

    // MARK: Sheets

    private static func startSheet(split: String, widths: [(Int, Int, Int)]) -> String {
        var out = xml + "<worksheet xmlns=\"\(main)\"><sheetViews><sheetView workbookViewId=\"0\">\(split)</sheetView></sheetViews><cols>"
        for (from, to, chars) in widths where to >= from {
            out += "<col min=\"\(from)\" max=\"\(to)\" width=\"\(chars)\" customWidth=\"1\"/>"
        }
        return out + "</cols><sheetData>"
    }

    private static let bothFrozen = "<pane xSplit=\"4\" ySplit=\"5\" topLeftCell=\"E6\" activePane=\"bottomRight\" state=\"frozen\"/>"

    private static func titles(_ lines: [String]) -> String {
        var out = ""
        for (i, line) in lines.enumerated() {
            var row = Row(i + 1)
            row.text(line, bold)
            out += row.end
        }
        return out
    }

    private static func attendanceSheet(_ course: String, _ teacher: String, _ section: String, _ r: Register, _ perWeek: Int) -> String {
        let weeks = (1...Register.weeks).filter { w in
            (1...perWeek).contains { r.isTaken(Register.index(week: w, classNo: $0)) }
        }
        let marks = weeks.count * perWeek
        var out = startSheet(split: bothFrozen, widths: [(1, 1, 6), (2, 2, 36), (3, 3, 17), (4, 4, 12), (5, 4 + marks, 9), (5 + marks, 7 + marks, 12)])
        out += titles(["Course: " + course, "Course teacher: " + teacher,
                       "Section \(section)    P = present, A = absent, - = not marked"])
        var weekRow = Row(4)
        weekRow.column = 4
        var merged = ""
        for w in weeks {
            let first = weekRow.column
            weekRow.text("Week \(w)", weekHead)
            for _ in 1..<perWeek { weekRow.empty(center) }
            if perWeek > 1 { merged += "<mergeCell ref=\"\(columnName(first))4:\(columnName(weekRow.column - 1))4\"/>" }
        }
        out += weekRow.end

        var head = Row(5)
        for h in columnHeads { head.text(h, bold) }
        for w in weeks {
            for c in 1...perWeek { head.text(classTitle(r, w, c, perWeek), c == 1 ? weekHead : classHead) }
        }
        for h in ["Present", "Classes", "Percentage"] { head.text(h, bold) }
        if marks > 0 { head.height = perWeek > 1 ? 48 : 32 }
        out += head.end

        for (n, s) in r.students.enumerated() {
            var row = Row(n + 6)
            row.student(n + 1, s)
            for w in weeks {
                for c in 1...perWeek {
                    row.text(s.marks[Register.index(week: w, classNo: c)]?.rawValue ?? "-", c == 1 ? weekStart : center)
                }
            }
            row.number(String(s.present), plain)
            row.number(String(s.marked), plain)
            if s.marked > 0 { row.number(String(Double(s.present) / Double(s.marked)), percent) }
            out += row.end
        }
        out += "</sheetData>"
        if !merged.isEmpty { out += "<mergeCells count=\"\(weeks.count)\">\(merged)</mergeCells>" }
        return out + "</worksheet>"
    }

    private static func performanceSheet(_ course: String, _ teacher: String, _ section: String, _ r: Register) -> String {
        let weeks = r.markedWeeks
        var out = startSheet(split: bothFrozen, widths: [(1, 1, 6), (2, 2, 36), (3, 3, 17), (4, 4, 12), (5, 7 + weeks.count, 10)])
        out += titles(["Course: " + course, "Course teacher: " + teacher, "Section \(section)    Weekly class performance, 0 to "
                       + "\(Register.maxPerformance), - = not marked (does not count)"])
        var head = Row(5)
        for h in columnHeads { head.text(h, bold) }
        for w in weeks { head.text("Week \(w)", classHead) }
        for h in ["Total", "Out of", "Average"] { head.text(h, bold) }
        out += head.end
        for (n, s) in r.students.enumerated() {
            var row = Row(n + 6)
            row.student(n + 1, s)
            for w in weeks {
                if let mark = s.performance[w] { row.number(String(mark), center) } else { row.text("-", center) }
            }
            row.number(String(s.performanceTotal), plain)
            row.number(String(s.performanceOutOf), plain)
            if !s.performance.isEmpty { row.number(s.performanceAverage, plain) }
            out += row.end
        }
        return out + "</sheetData></worksheet>"
    }

    private static func classTitle(_ r: Register, _ week: Int, _ classNo: Int, _ perWeek: Int) -> String {
        let i = Register.index(week: week, classNo: classNo)
        var date = ""
        if r.isTaken(i), let d = r.date(i) { date = d.short + "\n\(d.year)" }
        return perWeek == 1 ? date : ("Class \(classNo)\n" + date).trimmed
    }

    private struct Row {
        let line: Int
        var column = 0
        /// In points; 0 leaves it to Excel.
        var height = 0
        private var cells = ""

        init(_ line: Int) { self.line = line }

        private mutating func begin(_ style: Int) -> String {
            defer { column += 1 }
            return "<c r=\"\(ExcelFile.columnName(column))\(line)\" s=\"\(style)\""
        }

        mutating func text(_ v: String, _ style: Int) {
            cells += begin(style) + " t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xmlText(v))</t></is></c>"
        }

        mutating func number(_ v: String, _ style: Int) { cells += begin(style) + "><v>\(v)</v></c>" }

        mutating func empty(_ style: Int) { cells += begin(style) + "/>" }

        mutating func student(_ serial: Int, _ s: Student) {
            number(String(serial), ExcelFile.plain)
            text(s.name, ExcelFile.plain)
            text(s.hasEnrolment ? s.enrolment : "", ExcelFile.plain)
            text(s.roll, ExcelFile.plain)
        }

        var end: String {
            let size = height == 0 ? "" : " ht=\"\(height)\" customHeight=\"1\""
            return "<row r=\"\(line)\"\(size)>\(cells)</row>"
        }
    }

    static func columnName(_ index: Int) -> String {
        var name = ""
        var i = index + 1
        while i > 0 {
            name = String(UnicodeScalar(UInt8(65 + (i - 1) % 26))) + name
            i = (i - 1) / 26
        }
        return name
    }

    private static func type(_ part: String, _ kind: String) -> String {
        "<Override PartName=\"\(part)\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.\(kind)+xml\"/>"
    }

    private static func relationship(_ id: String, _ kind: String, _ target: String) -> String {
        "<Relationship Id=\"\(id)\" Type=\"\(docRel)/\(kind)\" Target=\"\(target)\"/>"
    }
}
