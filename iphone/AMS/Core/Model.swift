import Foundation

/// A mistake that is shown to the teacher as it is.
struct UserError: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The whole text fits the pattern.
    func fits(_ pattern: String) -> Bool {
        range(of: "^(?:" + pattern + ")$", options: .regularExpression) != nil
    }

    func replacing(pattern: String, with new: String) -> String {
        replacingOccurrences(of: pattern, with: new, options: .regularExpression)
    }
}

enum Mark: String, Codable, CaseIterable {
    case present = "P"
    case absent = "A"
    var label: String { self == .present ? "Present" : "Absent" }
}

/// A day without a time, so that travelling to another time zone never changes it.
struct Day: Codable, Equatable {
    var year: Int
    var month: Int
    var day: Int

    private static let calendar = Calendar(identifier: .gregorian)
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(_ date: Date = Date()) {
        let parts = Day.calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2027, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    var date: Date {
        Day.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    /// For example "5 Jan".
    var short: String { "\(day) \(Day.months[max(0, min(11, month - 1))])" }
    /// For example "5 Jan 2027".
    var text: String { "\(short) \(year)" }
}

struct Student: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// The enrolment number, or the roll number if there is none yet.
    var enrolment: String
    var roll: String
    /// By class index; a missing entry is not marked and does not count.
    var marks: [Int: Mark] = [:]
    /// By week from 1, each from 0 to 5.
    var performance: [Int: Int] = [:]

    init(name: String, enrolment: String, roll: String) {
        self.name = name
        self.enrolment = enrolment
        self.roll = roll
    }

    var hasEnrolment: Bool { enrolment != roll }
    var numbers: String { roll.isEmpty || !hasEnrolment ? enrolment : roll + "  ·  " + enrolment }

    var present: Int { marks.values.filter { $0 == .present }.count }
    var absent: Int { marks.values.filter { $0 == .absent }.count }
    var marked: Int { marks.count }
    /// For example "87.5%", or "" without marks.
    var percentText: String { marked == 0 ? "" : Analytics.percent(100 * Double(present) / Double(marked)) }
    func isBelow(_ limit: Int) -> Bool { marked > 0 && present * 100 < limit * marked }

    var performanceTotal: Int { performance.values.reduce(0, +) }
    var performanceOutOf: Int { performance.count * Register.maxPerformance }
    /// For example "3.5", or "" without marks.
    var performanceAverage: String {
        performance.isEmpty ? "" : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"),
                                          Double(performanceTotal) / Double(performance.count))
    }

    /// Every word must be in the name or one of the numbers.
    func matches(_ query: String) -> Bool {
        let all = (name + "\n" + enrolment + "\n" + roll).lowercased()
        return query.lowercased().split(whereSeparator: { $0.isWhitespace }).allSatisfy { all.contains($0) }
    }

    /// Numbers are compared without regard to capitals and surrounding spaces.
    static func key(_ number: String) -> String { number.trimmed.uppercased() }
}

/// The students of one section and their marks, for 16 weeks. Room for 6 classes a week is always kept,
/// so the number can be changed during the semester. Locked classes and weeks ignore every change.
struct Register: Codable, Equatable {
    static let weeks = 16
    static let maxPerWeek = 6
    static let classes = weeks * maxPerWeek
    static let maxPerformance = 5

    private(set) var students: [Student] = []
    private var dates: [Int: Day] = [:]
    private var locked: Set<Int> = []
    private var lockedWeeks: Set<Int> = []

    static func index(week: Int, classNo: Int) -> Int { (week - 1) * maxPerWeek + classNo - 1 }
    static func week(of index: Int) -> Int { index / maxPerWeek + 1 }
    static func classNo(of index: Int) -> Int { index % maxPerWeek + 1 }

    static func className(_ index: Int, perWeek: Int) -> String {
        "Week \(week(of: index))" + (perWeek == 1 ? "" : ", Class \(classNo(of: index))")
    }

    // MARK: Students

    func find(_ number: String) -> Student? {
        students.first { Student.key($0.enrolment) == Student.key(number) }
    }

    private func check(_ name: String, _ enrolment: String, except: UUID?) throws {
        if name.trimmed.isEmpty { throw UserError("Enter the student's name.") }
        if enrolment.trimmed.isEmpty { throw UserError("Enter the enrolment number, or the roll number again.") }
        if let other = find(enrolment), other.id != except {
            throw UserError("This enrolment number already belongs to \(other.name).")
        }
    }

    mutating func add(name: String, enrolment: String, roll: String) throws {
        try check(name, enrolment, except: nil)
        students.append(Student(name: name.trimmed, enrolment: enrolment.trimmed, roll: roll.trimmed))
    }

    mutating func edit(_ id: UUID, name: String, enrolment: String, roll: String) throws {
        try check(name, enrolment, except: id)
        guard let at = students.firstIndex(where: { $0.id == id }) else { return }
        students[at].name = name.trimmed
        students[at].enrolment = enrolment.trimmed
        students[at].roll = roll.trimmed
    }

    mutating func remove(_ id: UUID) { students.removeAll { $0.id == id } }

    /// Adds uploaded students. A known student gets the new details and keeps all marks; nobody is removed.
    /// Returns how many were new.
    mutating func merge(_ rows: [StudentList.Row]) throws -> Int {
        var added = 0
        for row in rows {
            if let known = find(row.enrolment) ?? findIncomplete(row) {
                let real = Student.key(row.enrolment) != Student.key(row.roll)
                try edit(known.id, name: row.name.isEmpty ? known.name : row.name,
                         enrolment: real ? row.enrolment : known.enrolment, roll: row.roll.isEmpty ? known.roll : row.roll)
            } else {
                try add(name: row.name.isEmpty ? "Name missing (\(row.enrolment))" : row.name,
                        enrolment: row.enrolment, roll: row.roll)
                added += 1
            }
        }
        return added
    }

    /// The same roll number, where the list or the app has no enrolment number for the student yet.
    private func findIncomplete(_ row: StudentList.Row) -> Student? {
        let roll = Student.key(row.roll)
        if roll.isEmpty { return nil }
        return students.first {
            Student.key($0.roll) == roll && (Student.key($0.enrolment) == roll || Student.key(row.enrolment) == roll)
        }
    }

    // MARK: Attendance

    func isTaken(_ index: Int) -> Bool { students.contains { $0.marks[index] != nil } }
    func isLocked(_ index: Int) -> Bool { locked.contains(index) && isTaken(index) }
    func date(_ index: Int) -> Day? { dates[index] }
    var takenClasses: [Int] { (0..<Register.classes).filter { isTaken($0) } }

    func count(_ mark: Mark?, in index: Int) -> Int { students.filter { $0.marks[index] == mark }.count }

    mutating func setDate(_ index: Int, _ day: Day) {
        if !isLocked(index) { dates[index] = day }
    }

    /// Everyone is present by default, so the first mark in a class records the whole class.
    mutating func take(_ id: UUID, _ index: Int, _ mark: Mark) {
        if isLocked(index) { return }
        if !isTaken(index) { markRestPresent(index) }
        guard let at = students.firstIndex(where: { $0.id == id }) else { return }
        students[at].marks[index] = mark
    }

    mutating func markRestPresent(_ index: Int) {
        if isLocked(index) { return }
        for at in students.indices where students[at].marks[index] == nil { students[at].marks[index] = .present }
        if dates[index] == nil { dates[index] = Day() }
    }

    mutating func clear(_ index: Int) {
        if isLocked(index) { return }
        for at in students.indices { students[at].marks[index] = nil }
        dates[index] = nil
    }

    /// A student without a mark in the other class becomes present.
    mutating func copy(from: Int, to: Int) {
        if isLocked(to) { return }
        for at in students.indices { students[at].marks[to] = students[at].marks[from] ?? .present }
        if dates[to] == nil { dates[to] = Day() }
    }

    /// For good: there is no way back in the app.
    mutating func lock(_ index: Int) {
        if students.isEmpty { return }
        if !isTaken(index) { markRestPresent(index) }
        if dates[index] == nil { dates[index] = Day() }
        locked.insert(index)
    }

    /// The class after the last taken one; Class 1 of the next week if this week had as many as the week before.
    func nextClass(perWeek: Int) -> Int {
        guard let last = takenClasses.last else { return 0 }
        let week = Register.week(of: last)
        var done = Register.classNo(of: last) >= perWeek
        if week > 1 && !done {
            let before = (1...perWeek).last { isTaken(Register.index(week: week - 1, classNo: $0)) } ?? 0
            done = before > 0 && Register.classNo(of: last) >= before
        }
        if !done { return last + 1 }
        return week < Register.weeks ? Register.index(week: week + 1, classNo: 1) : last
    }

    // MARK: Performance

    func performanceCount(_ week: Int) -> Int { students.filter { $0.performance[week] != nil }.count }
    func isPerformanceLocked(_ week: Int) -> Bool { lockedWeeks.contains(week) && performanceCount(week) > 0 }
    var markedWeeks: [Int] { (1...Register.weeks).filter { performanceCount($0) > 0 } }

    /// Everyone starts at 0, so the first mark in a week records the whole week.
    mutating func takePerformance(_ id: UUID, _ week: Int, _ mark: Int) {
        if isPerformanceLocked(week) || !(0...Register.maxPerformance).contains(mark) { return }
        if performanceCount(week) == 0 { markRestZero(week) }
        guard let at = students.firstIndex(where: { $0.id == id }) else { return }
        students[at].performance[week] = mark
    }

    mutating func markRestZero(_ week: Int) {
        if isPerformanceLocked(week) { return }
        for at in students.indices where students[at].performance[week] == nil { students[at].performance[week] = 0 }
    }

    mutating func clearPerformance(_ week: Int) {
        if isPerformanceLocked(week) { return }
        for at in students.indices { students[at].performance[week] = nil }
    }

    mutating func lockPerformance(_ week: Int) {
        if students.isEmpty { return }
        if performanceCount(week) == 0 { markRestZero(week) }
        lockedWeeks.insert(week)
    }
}

struct CourseInfo: Codable, Equatable {
    static let terms = ["Spring", "Summer", "Fall", "Winter"]
    static let levels = ["Bachelors", "Masters", "PhD"]

    var code = ""
    var title = ""
    var perWeek = 3
    /// Such as "Spring 2027", or empty.
    var semester = ""
    /// Such as "2022" or "2022-2023", or empty.
    var batch = ""
    var level = ""
    var department = ""

    var name: String { (code + " " + title).trimmed }

    /// Semester, batch, level and department, as far as they were entered.
    var details: [String] {
        [semester, batch.isEmpty ? "" : "Batch " + batch, level, department].filter { !$0.isEmpty }
    }

    /// The details without extra spaces, or an error with a message for the teacher.
    func checked() throws -> CourseInfo {
        var i = self
        i.code = code.trimmed
        i.title = title.trimmed
        i.semester = semester.trimmed
        i.batch = batch.trimmed.replacing(pattern: "\\s*[-–/]\\s*", with: "-")
        i.department = department.trimmed
        if i.code.isEmpty { throw UserError("Enter the course code.") }
        if i.title.isEmpty { throw UserError("Enter the course title.") }
        if !i.semester.isEmpty && !i.semester.fits("(Spring|Summer|Fall|Winter) 20\\d\\d") {
            throw UserError("Enter the year of the semester, for example 2027.")
        }
        if !i.batch.isEmpty && !i.batch.fits("\\d{4}(-\\d{2}(\\d{2})?)?") {
            throw UserError("Enter the batch as 2022 or 2022-2023.")
        }
        return i
    }

    func sameCourse(_ o: CourseInfo) -> Bool {
        name.lowercased() == o.name.lowercased() && semester == o.semester && batch == o.batch
            && level == o.level && department.lowercased() == o.department.lowercased()
    }

    /// Code, title, semester and batch, without the characters that a file name cannot have.
    var fileName: String {
        var n = name + (semester.isEmpty ? "" : ", " + semester) + (batch.isEmpty ? "" : ", Batch " + batch)
        n = CourseInfo.clean(n)
        if n.count > 100 { n = String(n.prefix(100)).trimmed }
        return n.isEmpty ? "Attendance" : n
    }

    static func clean(_ name: String) -> String {
        name.replacing(pattern: "[\\\\/:*?\"<>|\\p{Cntrl}]", with: "-").replacing(pattern: "^\\.+", with: "").trimmed
    }
}

struct Course: Codable, Identifiable, Equatable {
    static let sections = ["A", "B", "C", "D", "E", "F"]

    /// Never changes; a later course has a higher number.
    let id: Int
    var info: CourseInfo
    var registers: [String: Register] = [:]

    subscript(section: String) -> Register {
        get { registers[section] ?? Register() }
        set { registers[section] = newValue }
    }

    var usedSections: [String] { Course.sections.filter { !self[$0].students.isEmpty } }

    /// Tells why the classes per week cannot become fewer, or nil if they can.
    func problem(withPerWeek n: Int) -> String? {
        for s in Course.sections {
            for i in self[s].takenClasses where Register.classNo(of: i) > n {
                let place = "Section \(s) has attendance in Week \(Register.week(of: i)), Class \(Register.classNo(of: i)). "
                return place + (self[s].isLocked(i)
                    ? "It is locked, so the course needs at least \(Register.classNo(of: i)) classes per week."
                    : "Clear that class first.")
            }
        }
        return nil
    }
}

struct Settings: Codable, Equatable {
    var teacher = ""
    var email = ""
    var university = ""
    /// Attendance below it is shown in red.
    var limit = 75
    /// The section that was open last, by course.
    var openSection: [Int: String] = [:]
    /// The Excel file kept in the Files app, by course.
    var excelNames: [Int: String] = [:]

    static func checkedEmail(_ text: String) throws -> String {
        let address = text.trimmed
        if !address.isEmpty && !address.fits("[^\\s@,;<>\"]+@[^\\s@,;<>\".]+(\\.[^\\s@,;<>\".]+)+") {
            throw UserError("Enter a complete email address, for example name@university.edu.")
        }
        return address
    }
}
