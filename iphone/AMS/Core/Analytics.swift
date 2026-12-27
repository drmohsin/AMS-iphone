import Foundation

/// The figures behind the charts of the reports. Everything counts only what is recorded.
struct Analytics {
    static let attendanceBands = ["Below 60%", "60-69%", "70-79%", "80-89%", "90-100%"]
    static let performanceBands = ["0-0.9", "1-1.9", "2-2.9", "3-3.9", "4-5"]

    var classes: [Int] = []
    /// The percentage of students present in each recorded class.
    var classPercent: [Double] = []
    var weeks: [Int] = []
    var weekAverage: [Double] = []
    /// Present marks of all marks, in percent; nil without any.
    var attendance: Double?
    var performance: Double?
    var inAttendanceBand = [0, 0, 0, 0, 0]
    var inPerformanceBand = [0, 0, 0, 0, 0]
    /// Below the limit, the lowest percentage first.
    var low: [Student] = []
    /// Everyone with a mark above 0, the highest average first.
    var best: [Student] = []

    init(_ r: Register, limit: Int) {
        var present = 0
        var marked = 0
        for i in r.takenClasses {
            let p = r.count(.present, in: i)
            let n = p + r.count(.absent, in: i)
            classes.append(i)
            classPercent.append(100 * Double(p) / Double(n))
            present += p
            marked += n
        }
        if marked > 0 { attendance = 100 * Double(present) / Double(marked) }

        var total = 0
        var marks = 0
        for w in r.markedWeeks {
            let found = r.students.compactMap { $0.performance[w] }
            let sum = found.reduce(0, +)
            weeks.append(w)
            weekAverage.append(Double(sum) / Double(found.count))
            total += sum
            marks += found.count
        }
        if marks > 0 { performance = Double(total) / Double(marks) }

        for s in r.students {
            if s.marked > 0 {
                inAttendanceBand[max(0, min(4, s.present * 10 / s.marked - 5))] += 1
                if s.isBelow(limit) { low.append(s) }
            }
            if !s.performance.isEmpty {
                inPerformanceBand[min(4, s.performanceTotal / s.performance.count)] += 1
                if s.performanceTotal > 0 { best.append(s) }
            }
        }
        low = Analytics.sorted(low) { Double($0.present) / Double($0.marked) }
        best = Analytics.sorted(best) { -Double($0.performanceTotal) / Double($0.performance.count) }
    }

    /// Students with the same value stay in the order of the list.
    private static func sorted(_ list: [Student], by value: (Student) -> Double) -> [Student] {
        list.enumerated()
            .sorted { a, b in
                let x = value(a.element)
                let y = value(b.element)
                return x == y ? a.offset < b.offset : x < y
            }
            .map { $0.element }
    }

    /// One decimal at most; "-" for nil.
    static func number(_ v: Double?) -> String {
        guard let v = v else { return "-" }
        let t = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), v)
        return t.hasSuffix(".0") ? String(t.dropLast(2)) : t
    }

    static func percent(_ v: Double?) -> String { v == nil ? "-" : number(v) + "%" }

    /// For example "W3 C2", or "W3" with one class a week.
    static func shortName(_ index: Int, perWeek: Int) -> String {
        "W\(Register.week(of: index))" + (perWeek == 1 ? "" : " C\(Register.classNo(of: index))")
    }
}
