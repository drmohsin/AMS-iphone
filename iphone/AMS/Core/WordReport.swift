import Foundation

/// The report of one section as a real Word document: A4 landscape with tables that can be edited.
struct WordReport {
    struct Picture {
        var png: Data
        var width: Double
        var height: Double
    }

    /// What stands at the top; each may be empty.
    struct Input {
        var university = ""
        var course = ""
        var teacher = ""
        var section = ""
        var logo: Picture?
        var attendanceCharts: Picture?
        var performanceCharts: Picture?
    }

    private static let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    private static let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let drawing = "http://schemas.openxmlformats.org/drawingml/2006/"
    private static let package = "http://schemas.openxmlformats.org/package/2006/"
    private static let brand = "1F4E79"
    private static let red = "B71C1C"
    private static let gray = "616161"
    /// In twentieths of a point.
    private static let textWidth = 14570

    private var body = ""
    private var pictures: [Data] = []

    /// - Parameter withAttendance: false makes a report about performance only
    static func build(_ input: Input, _ r: Register, perWeek: Int, limit: Int, today: Day, withAttendance: Bool) -> Data {
        var report = WordReport()
        report.write(input, r, perWeek, limit, today, withAttendance)
        return report.pack()
    }

    private init() {}

    private mutating func write(_ input: Input, _ r: Register, _ perWeek: Int, _ limit: Int, _ today: Day, _ withAttendance: Bool) {
        let a = Analytics(r, limit: limit)
        let attendance = withAttendance && !a.classes.isEmpty
        let performance = !a.weeks.isEmpty
        if let logo = input.logo, logo.width > 0, logo.height > 0 {
            let scale = min(56 / logo.width, 56 / logo.height)
            picture(logo.png, logo.width * scale, logo.height * scale, "University logo")
        }
        if !input.university.isEmpty { paragraph(input.university, 28, bold: true) }
        paragraph(attendance && performance ? "Attendance and performance report"
            : attendance ? "Attendance report" : "Class performance report", 36, bold: true, color: WordReport.brand, after: 60)
        paragraph("Course: " + input.course, 22)
        if !input.teacher.isEmpty { paragraph("Course teacher: " + input.teacher, 22) }
        paragraph("\(input.section)  ·  \(r.students.count) students  ·  Made on \(today.text)", 22, after: 160)

        heading("Overview", newPage: false)
        var facts = [["Measure", "Value"], ["Students", String(r.students.count)]]
        if attendance {
            facts.append(["Classes taken", String(a.classes.count)])
            facts.append(["Overall attendance", Analytics.percent(a.attendance)])
            facts.append(["Students below \(limit)%", String(a.low.count)])
        }
        if performance {
            facts.append(["Weeks with performance marks", String(a.weeks.count)])
            facts.append(["Average performance", Analytics.number(a.performance) + " of \(Register.maxPerformance)"])
        }
        table(facts, [4200, 2200], centerFrom: 1)
        if attendance { writeAttendance(input, r, a, perWeek, limit) }
        if performance { writePerformance(input, r, a) }
        paragraph("Teacher's signature: ______________________________          Date: ____________________", 22, before: 480)
    }

    private mutating func writeAttendance(_ input: Input, _ r: Register, _ a: Analytics, _ perWeek: Int, _ limit: Int) {
        heading("Attendance", newPage: true)
        if let p = input.attendanceCharts { picture(p.png, 728, 728 * p.height / p.width, "Attendance charts") }
        paragraph("Students below \(limit)%", 24, bold: true, color: WordReport.brand, before: 160, after: 60, keepNext: true)
        if a.low.isEmpty {
            paragraph("None.", 22, after: 120)
        } else {
            var rows = [["Student Name", "Enrolment No", "Roll No", "Present", "Classes", "%"]]
            for s in a.low {
                rows.append([s.name, s.hasEnrolment ? s.enrolment : "", s.roll, String(s.present), String(s.marked), s.percentText])
            }
            table(rows, [4600, 2300, 1700, 1100, 1100, 1100], centerFrom: 3)
        }
        heading("Attendance of each student", newPage: true)
        var rows = [["S.No.", "Student Name", "Enrolment No", "Roll No", "Present", "Classes", "%", "Absent in"]]
        var low: Set<Int> = []
        for (n, s) in r.students.enumerated() {
            let absent = a.classes.filter { s.marks[$0] == .absent }.map { Analytics.shortName($0, perWeek: perWeek) }
            if s.isBelow(limit) { low.insert(n + 1) }
            var row: [String] = [String(n + 1), s.name, s.hasEnrolment ? s.enrolment : "", s.roll]
            row += [String(s.present), String(s.marked)]
            row += [s.marked == 0 ? "-" : s.percentText, absent.joined(separator: ", ")]
            rows.append(row)
        }
        table(rows, [750, 3500, 2000, 1450, 950, 950, 950, 4020], centerFrom: 4, leftAgain: 7, redRows: low, redColumn: 6)
        paragraph("W = week" + (perWeek == 1 ? "" : ", C = class") + ". Classes without a mark do not count.", 18, color: WordReport.gray)
    }

    private mutating func writePerformance(_ input: Input, _ r: Register, _ a: Analytics) {
        heading("Class performance", newPage: true)
        if let p = input.performanceCharts { picture(p.png, 728, 728 * p.height / p.width, "Performance charts") }
        heading("Performance of each student", newPage: false)
        var head: [String] = ["S.No.", "Student Name", "Roll No"]
        head += a.weeks.map { "W\($0)" }
        head += ["Total", "Out of", "Average"]
        var rows: [[String]] = [head]
        for (n, s) in r.students.enumerated() {
            var row: [String] = [String(n + 1), s.name, s.roll.isEmpty ? s.enrolment : s.roll]
            for w in a.weeks {
                if let mark = s.performance[w] { row.append(String(mark)) } else { row.append("-") }
            }
            row.append(String(s.performanceTotal))
            row.append(String(s.performanceOutOf))
            row.append(s.performanceAverage.isEmpty ? "-" : s.performanceAverage)
            rows.append(row)
        }
        let each = min(510, (WordReport.textWidth - 6920) / a.weeks.count) // 16 weeks just fit
        var widths: [Int] = [620, 2600, 1350]
        widths += Array(repeating: each, count: a.weeks.count)
        widths += [750, 750, 850]
        table(rows, widths, centerFrom: 3)
        paragraph("Marks are from 0 to \(Register.maxPerformance). Weeks without a mark (-) do not count.", 18, color: WordReport.gray)
    }

    // MARK: Pieces

    private mutating func heading(_ text: String, newPage: Bool) {
        body += "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/>" + (newPage ? "<w:pageBreakBefore/>" : "") + "</w:pPr>"
            + "<w:r><w:t xml:space=\"preserve\">\(xmlText(text))</w:t></w:r></w:p>"
    }

    private mutating func paragraph(_ text: String, _ halfPoints: Int, bold: Bool = false, color: String = "000000",
                                    before: Int = 0, after: Int = 0, keepNext: Bool = false) {
        body += "<w:p><w:pPr>" + (keepNext ? "<w:keepNext/>" : "")
            + "<w:spacing w:before=\"\(before)\" w:after=\"\(after)\"/></w:pPr>"
            + WordReport.run(text, halfPoints, bold, color) + "</w:p>"
    }

    private static func run(_ text: String, _ halfPoints: Int, _ bold: Bool, _ color: String) -> String {
        "<w:r><w:rPr>" + (bold ? "<w:b/>" : "") + "<w:color w:val=\"\(color)\"/><w:sz w:val=\"\(halfPoints)\"/></w:rPr>"
            + "<w:t xml:space=\"preserve\">\(xmlText(text))</w:t></w:r>"
    }

    /// The first row is the head and is repeated on every page.
    private mutating func table(_ rows: [[String]], _ widths: [Int], centerFrom: Int, leftAgain: Int = -1,
                                redRows: Set<Int> = [], redColumn: Int = -1) {
        var out = "<w:tbl><w:tblPr><w:tblW w:w=\"\(widths.reduce(0, +))\" w:type=\"dxa\"/><w:tblBorders>"
        for side in ["top", "left", "bottom", "right", "insideH", "insideV"] {
            out += "<w:\(side) w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"BFBFBF\"/>"
        }
        out += "</w:tblBorders><w:tblLayout w:type=\"fixed\"/><w:tblCellMar><w:left w:w=\"40\" w:type=\"dxa\"/>"
        out += "<w:right w:w=\"40\" w:type=\"dxa\"/></w:tblCellMar></w:tblPr><w:tblGrid>"
        for width in widths { out += "<w:gridCol w:w=\"\(width)\"/>" }
        out += "</w:tblGrid>"
        for (i, row) in rows.enumerated() {
            let head = i == 0
            let fill = head ? WordReport.brand : i % 2 == 0 ? "F3F6F9" : ""
            out += "<w:tr><w:trPr><w:cantSplit/>" + (head ? "<w:tblHeader/>" : "") + "</w:trPr>"
            for (c, width) in widths.enumerated() {
                let low = redRows.contains(i) && c == redColumn
                out += "<w:tc><w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/>"
                if !fill.isEmpty { out += "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"\(fill)\"/>" }
                out += "<w:vAlign w:val=\"center\"/></w:tcPr><w:p><w:pPr><w:spacing w:before=\"30\" w:after=\"30\"/>"
                if c >= centerFrom && c != leftAgain { out += "<w:jc w:val=\"center\"/>" }
                out += "</w:pPr>" + WordReport.run(row[c], 19, head || low, head ? "FFFFFF" : low ? WordReport.red : "000000") + "</w:p></w:tc>"
            }
            out += "</w:tr>"
        }
        body += out + "</w:tbl><w:p><w:pPr><w:spacing w:after=\"60\"/></w:pPr></w:p>"
    }

    private mutating func picture(_ png: Data, _ width: Double, _ height: Double, _ description: String) {
        pictures.append(png)
        let n = pictures.count
        let size = "cx=\"\(Int(width * 12700))\" cy=\"\(Int(height * 12700))\""
        var out = "<w:p><w:pPr><w:spacing w:after=\"80\"/></w:pPr><w:r><w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\">"
        out += "<wp:extent \(size)/><wp:docPr id=\"\(n)\" name=\"Picture \(n)\" descr=\"\(description)\"/><a:graphic>"
        out += "<a:graphicData uri=\"\(WordReport.drawing)picture\"><pic:pic><pic:nvPicPr><pic:cNvPr id=\"\(n)\" name=\"Picture \(n)\"/>"
        out += "<pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"rId\(n + 1)\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>"
        out += "<pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext \(size)/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr>"
        body += out + "</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>"
    }

    private static func relationship(_ id: String, _ kind: String, _ target: String) -> String {
        "<Relationship Id=\"\(id)\" Type=\"\(rel)/\(kind)\" Target=\"\(target)\"/>"
    }

    private static func field(_ name: String) -> String {
        "<w:fldSimple w:instr=\"\(name)\">" + run("1", 18, false, gray) + "</w:fldSimple>"
    }

    private func pack() -> Data {
        let xml = ExcelFile.xml
        let word = "application/vnd.openxmlformats-officedocument.wordprocessingml."
        var types = xml + "<Types xmlns=\"\(WordReport.package)content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd"
        types += ".openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        types += "<Default Extension=\"png\" ContentType=\"image/png\"/>"
        for (part, kind) in [("document", "document.main"), ("styles", "styles"), ("footer1", "footer")] {
            types += "<Override PartName=\"/word/\(part).xml\" ContentType=\"\(word)\(kind)+xml\"/>"
        }
        let root = xml + "<Relationships xmlns=\"\(WordReport.package)relationships\">"
            + WordReport.relationship("rId1", "officeDocument", "word/document.xml") + "</Relationships>"
        var rels = xml + "<Relationships xmlns=\"\(WordReport.package)relationships\">"
        rels += WordReport.relationship("rId0", "styles", "styles.xml") + WordReport.relationship("rId1", "footer", "footer1.xml")
        var files: [(name: String, content: Data)] = []
        for (i, png) in pictures.enumerated() {
            rels += WordReport.relationship("rId\(i + 2)", "image", "media/image\(i + 1).png")
            files.append(("word/media/image\(i + 1).png", png))
        }
        var document = xml + "<w:document xmlns:w=\"\(WordReport.w)\" xmlns:r=\"\(WordReport.rel)\" "
        document += "xmlns:wp=\"\(WordReport.drawing)wordprocessingDrawing\" xmlns:a=\"\(WordReport.drawing)main\" "
        document += "xmlns:pic=\"\(WordReport.drawing)picture\"><w:body>" + body
        document += "<w:sectPr><w:footerReference w:type=\"default\" r:id=\"rId1\"/><w:pgSz w:w=\"16838\" w:h=\"11906\" w:orient=\"landscape\"/>"
        document += "<w:pgMar w:top=\"1000\" w:right=\"1134\" w:bottom=\"1000\" w:left=\"1134\" w:header=\"500\" w:footer=\"500\" w:gutter=\"0\"/>"
        document += "</w:sectPr></w:body></w:document>"
        let footer = xml + "<w:ftr xmlns:w=\"\(WordReport.w)\"><w:p><w:pPr><w:jc w:val=\"right\"/></w:pPr>"
            + WordReport.run("Page ", 18, false, WordReport.gray) + WordReport.field("PAGE")
            + WordReport.run(" of ", 18, false, WordReport.gray) + WordReport.field("NUMPAGES") + "</w:p></w:ftr>"
        var styles = xml + "<w:styles xmlns:w=\"\(WordReport.w)\"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Calibri\" "
        styles += "w:hAnsi=\"Calibri\" w:eastAsia=\"Calibri\" w:cs=\"Calibri\"/><w:sz w:val=\"22\"/></w:rPr></w:rPrDefault></w:docDefaults>"
        styles += "<w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style>"
        styles += "<w:style w:type=\"paragraph\" w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/><w:basedOn w:val=\"Normal\"/>"
        styles += "<w:next w:val=\"Normal\"/><w:pPr><w:keepNext/><w:spacing w:before=\"200\" w:after=\"120\"/><w:outlineLvl w:val=\"0\"/></w:pPr>"
        styles += "<w:rPr><w:b/><w:color w:val=\"\(WordReport.brand)\"/><w:sz w:val=\"30\"/></w:rPr></w:style></w:styles>"
        files.insert(("[Content_Types].xml", Data((types + "</Types>").utf8)), at: 0)
        files.append(("_rels/.rels", Data(root.utf8)))
        files.append(("word/_rels/document.xml.rels", Data((rels + "</Relationships>").utf8)))
        files.append(("word/document.xml", Data(document.utf8)))
        files.append(("word/footer1.xml", Data(footer.utf8)))
        files.append(("word/styles.xml", Data(styles.utf8)))
        return Zip.pack(files)
    }
}
