import UIKit

/// The report of one section, A4 landscape: a page with figures and charts, then the attendance sheet with a column
/// for each recorded class, then the performance sheet with a column for each marked week. Many students or classes
/// continue on more pages; the totals are beside the last columns.
final class SectionPdf: PdfPainter {
    static let rows = 25
    static let columns = 24
    static let chartSize = CGSize(width: 842 - 2 * PdfPainter.margin, height: 200)

    private static let tableTop: CGFloat = 98
    private static let headHeight: CGFloat = 63
    private static let rowHeight: CGFloat = 14
    private static let fixed: [CGFloat] = [28, 160, 86, 56]
    private static let fixedNames = ["S.No.", "Student Name", "Enrolment No", "Roll No"]
    private static let totalWidth: CGFloat = 40

    private let register: Register
    private let perWeek: Int
    private let limit: Int
    private let today: Day
    private let figures: Analytics
    private let attendance: Bool
    private let performance: Bool
    private var sheets: [Sheet] = []

    /// - Parameters:
    ///   - limit: percentages below it are red
    ///   - withAttendance: false makes a report about performance only
    init(_ heading: ReportHeading, _ register: Register, perWeek: Int, limit: Int, today: Day, withAttendance: Bool) {
        self.register = register
        self.perWeek = perWeek
        self.limit = limit
        self.today = today
        let found = Analytics(register, limit: limit)
        figures = found
        attendance = withAttendance && !found.classes.isEmpty
        performance = !found.weeks.isEmpty
        super.init(heading, width: 842, height: 595)
        if attendance { sheets.append(attendanceSheet()) }
        if performance { sheets.append(performanceSheet()) }
    }

    override var pages: Int { 1 + sheets.reduce(0) { $0 + pageCount($1) } }

    override func draw(page: Int) {
        if page == 0 {
            drawOverview()
            return
        }
        var at = page - 1
        for sheet in sheets {
            if at < pageCount(sheet) {
                draw(sheet, part: at, page: page)
                return
            }
            at -= pageCount(sheet)
        }
    }

    // MARK: Figures and charts

    private func drawOverview() {
        let name = attendance && performance ? "Attendance and performance report"
            : attendance ? "Attendance report" : "Class performance report"
        drawHeading(name + "  ·  " + heading.section)
        var tiles: [(figure: String, meaning: String)] = [(String(register.students.count), "Students")]
        if attendance {
            tiles.append((String(figures.classes.count), "Classes taken"))
            tiles.append((Analytics.percent(figures.attendance), "Overall attendance"))
            tiles.append((String(figures.low.count), "Students below \(limit)%"))
        }
        if performance {
            tiles.append((String(figures.weeks.count), "Weeks with marks"))
            tiles.append((Analytics.number(figures.performance) + " / \(Register.maxPerformance)", "Average performance"))
        }
        drawTiles(top: 100, tiles)
        var top: CGFloat = 158
        let each: CGFloat = 186
        if attendance {
            drawCharts(top: top, height: each, ofAttendance: true, withList: true)
            top += each + 12
        }
        if performance { drawCharts(top: top, height: each, ofAttendance: false, withList: true) }
        drawFoot(page: 0, note: "W = week" + (perWeek == 1 ? "" : ", C = class")
            + "  ·  Only recorded classes and weeks count  ·  Made on " + today.text, signature: false)
    }

    /// One row: over time, how the students are spread, and the names to look at.
    private func drawCharts(top: CGFloat, height: CGFloat, ofAttendance: Bool, withList: Bool) {
        let listWidth: CGFloat = withList ? 200 : 0
        let spread: CGFloat = withList ? 210 : 260
        let first = right - margin - spread - 18 - (withList ? listWidth + 18 : 0)
        let time = CGRect(x: margin, y: top, width: first, height: height)
        let bands = CGRect(x: time.maxX + 18, y: top, width: spread, height: height)
        let names = CGRect(x: bands.maxX + 18, y: top, width: listWidth, height: height)
        if ofAttendance {
            drawBars(time, Bars(title: perWeek == 1 ? "Students present in each week" : "Students present in each class",
                                labels: figures.classes.map { Analytics.shortName($0, perWeek: perWeek) },
                                values: figures.classPercent, ticks: [0, 25, 50, 75, 100], unit: "%",
                                limit: Double(limit), note: "- - -  limit \(limit)%"))
            drawBars(bands, spreadBars("Number of students by attendance", Analytics.attendanceBands, figures.inAttendanceBand))
        } else {
            drawBars(time, Bars(title: "Average performance mark in each week", labels: figures.weeks.map { "W\($0)" },
                                values: figures.weekAverage, ticks: [0, 1, 2, 3, 4, 5]))
            drawBars(bands, spreadBars("Number of students by average mark", Analytics.performanceBands, figures.inPerformanceBand))
        }
        if !withList { return }
        if ofAttendance {
            drawList(names, title: "Students below \(limit)%", rows: figures.low.map { ($0.name, $0.percentText) },
                     empty: "None", color: PdfPainter.red)
        } else {
            drawList(names, title: "Highest average marks (first 10)",
                     rows: figures.best.prefix(10).map { ($0.name, $0.performanceAverage + " / \(Register.maxPerformance)") },
                     empty: "No marks above 0 yet", color: .black)
        }
    }

    /// Whole numbers with room for the figure above the highest bar.
    private func spreadBars(_ title: String, _ labels: [String], _ counts: [Int]) -> Bars {
        var step = (max(4, counts.max() ?? 0) + 3) / 4
        if step > 5 { step = (step + 4) / 5 * 5 }
        return Bars(title: title, labels: labels, values: counts.map { Double($0) }, ticks: (0...4).map { Double($0 * step) })
    }

    /// The two charts as a picture for the Word report; nil if there is nothing to draw.
    func chartPicture(ofAttendance: Bool) -> WordReport.Picture? {
        if ofAttendance ? !attendance : !performance { return nil }
        let size = SectionPdf.chartSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.5
        format.opaque = true
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { c in
            fill(CGRect(origin: .zero, size: size), .white)
            c.cgContext.translateBy(x: -margin, y: 0)
            drawCharts(top: 0, height: size.height, ofAttendance: ofAttendance, withList: false)
        }
        return WordReport.Picture(png: png, width: Double(size.width), height: Double(size.height))
    }

    // MARK: Tables

    private struct Cell {
        var text: String
        var red = false
    }

    /// All students for the first columns come first, then all students for the next columns.
    private struct Sheet {
        var title: String
        var note: String
        var heads: [String]
        var totalNames: [String]
        var cell: (Student, Int) -> Cell
        var totals: (Student) -> [Cell]
    }

    private func attendanceSheet() -> Sheet {
        let classes = figures.classes
        let limit = self.limit
        return Sheet(
            title: "Attendance sheet  ·  \(heading.section)  ·  \(register.students.count) students  ·  \(classes.count) classes taken",
            note: "W = week, C = class, P = present, A = absent, - = not marked (does not count)",
            heads: classes.map { i in
                Analytics.shortName(i, perWeek: perWeek) + (register.date(i).map { ", " + $0.short } ?? "")
            },
            totalNames: ["Present", "Classes", "%"],
            cell: { s, column in
                let mark = s.marks[classes[column]]
                return Cell(text: mark?.rawValue ?? "-", red: mark == .absent)
            },
            totals: { s in
                let percent = s.percentText.replacingOccurrences(of: "%", with: "")
                return [Cell(text: String(s.present)), Cell(text: String(s.marked)),
                        Cell(text: percent.isEmpty ? "-" : percent, red: s.isBelow(limit))]
            })
    }

    private func performanceSheet() -> Sheet {
        let weeks = figures.weeks
        let count = weeks.count == 1 ? "1 week marked" : "\(weeks.count) weeks marked"
        return Sheet(
            title: "Performance sheet  ·  \(heading.section)  ·  \(register.students.count) students  ·  \(count)",
            note: "Marks from 0 to \(Register.maxPerformance) in each week, - = not marked (does not count)",
            heads: weeks.map { "Week \($0)" },
            totalNames: ["Total", "Out of", "Average"],
            cell: { s, column in Cell(text: s.performance[weeks[column]].map { String($0) } ?? "-") },
            totals: { s in
                [Cell(text: String(s.performanceTotal)), Cell(text: String(s.performanceOutOf)),
                 Cell(text: s.performanceAverage.isEmpty ? "-" : s.performanceAverage)]
            })
    }

    private func parts(_ n: Int, _ each: Int) -> Int { max(1, (n + each - 1) / each) }

    private var studentParts: Int { parts(register.students.count, SectionPdf.rows) }

    private func pageCount(_ s: Sheet) -> Int { studentParts * parts(s.heads.count, SectionPdf.columns) }

    private func draw(_ sheet: Sheet, part: Int, page: Int) {
        drawHeading(sheet.title)
        let firstStudent = part % studentParts * SectionPdf.rows
        let firstColumn = part / studentParts * SectionPdf.columns
        let students = Array(register.students.dropFirst(firstStudent).prefix(SectionPdf.rows))
        let shown = Array(sheet.heads.indices.dropFirst(firstColumn).prefix(SectionPdf.columns))
        let last = firstColumn + SectionPdf.columns >= sheet.heads.count
        let totalNames = last ? sheet.totalNames : []

        var edges: [CGFloat] = [margin]
        for w in SectionPdf.fixed { edges.append(edges[edges.count - 1] + w) }
        let room = right - edges[edges.count - 1] - SectionPdf.totalWidth * CGFloat(totalNames.count)
        let each = min(24, room / CGFloat(max(1, shown.count)))
        for _ in shown { edges.append(edges[edges.count - 1] + each) }
        for _ in totalNames { edges.append(edges[edges.count - 1] + SectionPdf.totalWidth) }
        let end = edges[edges.count - 1]
        let firstTotal = SectionPdf.fixed.count + shown.count

        let row = SectionPdf.rowHeight
        let body = SectionPdf.tableTop + SectionPdf.headHeight
        let bottom = body + row * CGFloat(students.count)
        for r in students.indices where r % 2 == 1 {
            fill(CGRect(x: margin, y: body + row * CGFloat(r), width: end - margin, height: row), PdfPainter.tint)
        }
        fill(CGRect(x: margin, y: SectionPdf.tableTop, width: end - margin, height: SectionPdf.headHeight), PdfPainter.brand)
        for r in 0...students.count { line(margin, body + row * CGFloat(r), end, body + row * CGFloat(r)) }
        for x in edges { line(x, body, x, bottom) }

        let headLine = body - 6
        style(8, bold: true, .white)
        for i in SectionPdf.fixed.indices { left(SectionPdf.fixedNames[i], edges[i], edges[i + 1], headLine) }
        style(7, bold: true, .white)
        for (i, column) in shown.enumerated() {
            let at = SectionPdf.fixed.count + i
            upright(sheet.heads[column], (edges[at] + edges[at + 1]) / 2, headLine)
        }
        style(8, bold: true, .white)
        for (i, name) in totalNames.enumerated() {
            centered(name, (edges[firstTotal + i] + edges[firstTotal + i + 1]) / 2, headLine)
        }

        for (r, s) in students.enumerated() {
            let y = body + row * CGFloat(r) + 10
            style(8)
            let cells = [String(firstStudent + r + 1), s.name, s.hasEnrolment ? s.enrolment : "", s.roll]
            for (i, text) in cells.enumerated() { left(text, edges[i], edges[i + 1], y) }
            for (i, column) in shown.enumerated() {
                put(sheet.cell(s, column), between: edges, SectionPdf.fixed.count + i, y)
            }
            if last {
                for (i, cell) in sheet.totals(s).enumerated() { put(cell, between: edges, firstTotal + i, y) }
            }
        }
        drawFoot(page: page, note: sheet.note + "  ·  Made on " + today.text, signature: true)
    }

    private func put(_ cell: Cell, between edges: [CGFloat], _ i: Int, _ y: CGFloat) {
        style(8, bold: cell.red, cell.red ? PdfPainter.red : .black)
        centered(cell.text, (edges[i] + edges[i + 1]) / 2, y)
    }
}
