import UIKit

/// One upright A4 page for each student: attendance in every class and the performance mark of every week.
final class StudentPdf: PdfPainter {
    private static let gridTop: CGFloat = 222
    private static let row: CGFloat = 17
    private static let weekColumn: CGFloat = 70

    private let register: Register
    private let perWeek: Int
    private let limit: Int
    private let today: Day
    private let students: [Student]
    private let figures: Analytics
    private let weekAverage: [Double?]

    /// - Parameter students: those who get a page, all from the register
    init(_ heading: ReportHeading, _ register: Register, perWeek: Int, limit: Int, today: Day, students: [Student]) {
        self.register = register
        self.perWeek = perWeek
        self.limit = limit
        self.today = today
        self.students = students
        let found = Analytics(register, limit: limit)
        var averages = [Double?](repeating: nil, count: Register.weeks)
        for (i, w) in found.weeks.enumerated() { averages[w - 1] = found.weekAverage[i] }
        figures = found
        weekAverage = averages
        super.init(heading, width: 595, height: 842)
    }

    override var pages: Int { students.count }

    override func draw(page: Int) {
        let s = students[page]
        drawHeading("Student report  ·  " + heading.section)
        style(16, bold: true)
        left(s.name, margin - 3, right, 114)
        style(10, bold: false, PdfPainter.muted)
        var numbers: [String] = []
        if s.hasEnrolment { numbers.append("Enrolment No: " + s.enrolment) }
        if !s.roll.isEmpty { numbers.append("Roll No: " + s.roll) }
        left(numbers.joined(separator: "     "), margin - 3, right, 130)

        let average = s.performanceAverage
        drawTiles(top: 140, [
            (s.marked == 0 ? "-" : s.percentText, "Attendance"),
            ("\(s.present) of \(s.marked)", "Classes present"),
            (String(s.absent), "Classes absent"),
            (s.performance.isEmpty ? "-" : "\(s.performanceTotal) / \(s.performanceOutOf)", "Performance total"),
            (average.isEmpty ? "-" : average + " / \(Register.maxPerformance)", "Average mark")
        ])
        let low = s.isBelow(limit)
        let verdict = s.marked == 0 ? "No classes marked yet." : low ? "Attendance is below the limit of \(limit)%."
            : "Attendance meets the limit of \(limit)%."
        style(9, bold: low, low ? PdfPainter.red : PdfPainter.muted)
        left(verdict + "  Whole section: attendance " + Analytics.percent(figures.attendance) + ", average mark "
             + Analytics.number(figures.performance), margin - 3, right, 198)

        drawGrid(s)
        drawBars(CGRect(x: margin, y: 540, width: right - margin, height: 208), Bars(
            title: "Class performance in each week (0 to \(Register.maxPerformance))",
            labels: (1...Register.weeks).map { "W\($0)" },
            values: (1...Register.weeks).map { w in s.performance[w].map { Double($0) } },
            ticks: [0, 1, 2, 3, 4, 5],
            note: figures.weeks.isEmpty ? "No performance marks yet" : "Bar = student,  black line = section average",
            compare: weekAverage))
        drawFoot(page: page, note: "- = not marked (does not count)  ·  Made on " + today.text, signature: true)
    }

    private func drawGrid(_ s: Student) {
        let top = StudentPdf.gridTop
        let row = StudentPdf.row
        let first = margin + StudentPdf.weekColumn
        let each = (right - first) / CGFloat(perWeek)
        func middle(_ n: Int) -> CGFloat { first + each * (CGFloat(n) - 0.5) }

        style(9.5, bold: true)
        left("Attendance in each class", margin - 3, right, top - 6)
        fill(CGRect(x: margin, y: top, width: right - margin, height: row), PdfPainter.brand)
        style(8.5, bold: true, .white)
        left("Week", margin, first, top + 12)
        for n in 1...perWeek { centered(perWeek == 1 ? "Attendance" : "Class \(n)", middle(n), top + 12) }
        for w in 1...Register.weeks {
            let y = top + row * CGFloat(w)
            if w % 2 == 0 { fill(CGRect(x: margin, y: y, width: right - margin, height: row), PdfPainter.tint) }
            style(8.5)
            left("Week \(w)", margin, first, y + 12)
            for n in 1...perWeek {
                let i = Register.index(week: w, classNo: n)
                if !register.isTaken(i) { continue }
                let mark = s.marks[i]
                var word = "-"
                if let mark = mark { word = perWeek > 4 ? mark.rawValue : mark.label }
                if let date = register.date(i) { word += ", " + date.short }
                style(8.5, bold: mark == .absent, mark == .absent ? PdfPainter.red : .black)
                centered(word, middle(n), y + 12)
            }
        }
        let bottom = top + row * CGFloat(Register.weeks + 1)
        for w in 1...(Register.weeks + 1) { line(margin, top + row * CGFloat(w), right, top + row * CGFloat(w)) }
        line(margin, top + row, margin, bottom)
        for n in 0...perWeek { line(first + each * CGFloat(n), top + row, first + each * CGFloat(n), bottom) }
    }
}
