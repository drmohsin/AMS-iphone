import UIKit

enum ReportKind {
    case pdf, word, students, performancePdf, performanceWord, performanceExcel

    fileprivate var title: String {
        switch self {
        case .pdf, .word: return "Report"
        case .students: return "Student reports"
        case .performancePdf, .performanceWord, .performanceExcel: return "Performance"
        }
    }

    fileprivate var ending: String {
        switch self {
        case .pdf, .students, .performancePdf: return "pdf"
        case .word, .performanceWord: return "docx"
        case .performanceExcel: return "xlsx"
        }
    }
}

/// Makes the reports of one section. It holds copies, so it can work while the teacher goes on marking.
struct Reporter {
    var course: Course
    var section: String
    var settings: Settings
    var logo: UIImage?
    var folder: URL
    var today = Day()

    var about: String { ([course.info.name] + course.info.details).joined(separator: "  ·  ") }

    /// - Parameter student: only this one, for the report of all students
    func save(_ kind: ReportKind, student: Student? = nil) throws -> URL {
        var title = kind.title
        if let s = student { title = "Student report " + CourseInfo.clean(s.roll.isEmpty ? s.enrolment : s.roll) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(
            "\(course.info.fileName), Section \(section), \(title), \(today.text).\(kind.ending)")
        try make(kind, student).write(to: url, options: .atomic)
        return url
    }

    func make(_ kind: ReportKind, _ student: Student? = nil) -> Data {
        let register = course[section]
        let perWeek = course.info.perWeek
        let limit = settings.limit
        if kind == .performanceExcel { return ExcelFile.performance(course, section: section, teacher: settings.teacher) }
        let heading = ReportHeading(logo: logo, university: settings.university, course: about,
                                    teacher: settings.teacher, section: "Section \(section)")
        if kind == .students {
            return StudentPdf(heading, register, perWeek: perWeek, limit: limit, today: today,
                              students: student.map { [$0] } ?? register.students).data()
        }
        let all = kind == .pdf || kind == .word
        let pdf = SectionPdf(heading, register, perWeek: perWeek, limit: limit, today: today, withAttendance: all)
        if kind == .pdf || kind == .performancePdf { return pdf.data() }
        var input = WordReport.Input(university: heading.university, course: about, teacher: heading.teacher, section: heading.section)
        if let logo = logo, let png = logo.pngData() {
            input.logo = WordReport.Picture(png: png, width: Double(logo.size.width), height: Double(logo.size.height))
        }
        input.attendanceCharts = pdf.chartPicture(ofAttendance: true)
        input.performanceCharts = pdf.chartPicture(ofAttendance: false)
        return WordReport.build(input, register, perWeek: perWeek, limit: limit, today: today, withAttendance: all)
    }
}
