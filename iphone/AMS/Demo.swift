#if DEBUG
import UIKit

/// Made-up students for the automatic tests and pictures. It is not in the app that teachers get.
enum Demo {
    static let info = CourseInfo(code: "EE-457", title: "Power System Protection", perWeek: 3, semester: "Spring 2027",
                                 batch: "2022-2023", level: "Bachelors", department: "Electrical Engineering")

    static func register(students: Int, weeks: Int, perWeek: Int = 3, longName: Bool = true) -> Register {
        var r = Register()
        for n in 1...students {
            try? r.add(name: longName && n == 4 ? "Student with a rather long family name 4" : "Student \(n)",
                       enrolment: "NED/\(1000 + n)/2023", roll: "EE-\(100 + n)")
        }
        let ids = r.students.map { $0.id }
        for w in 1..<(weeks + 1) {
            for c in 1...perWeek {
                let i = Register.index(week: w, classNo: c)
                r.setDate(i, Day(Day(year: 2027, month: 1, day: 4).date.addingTimeInterval(Double((w - 1) * 7 + (c - 1) * 2) * 86_400)))
                r.markRestPresent(i)
                for (n, id) in ids.enumerated() where (n == 3 && w <= weeks / 2) || (n * 7 + i) % 17 == 0 { r.take(id, i, .absent) }
            }
            for (n, id) in ids.enumerated() { r.takePerformance(id, w, (n * 3 + w) % 6) }
        }
        return r
    }

    @MainActor static func store() -> Store {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("demo-" + UUID().uuidString)
        let store = Store(folder: folder.appendingPathComponent("data"), documents: folder.appendingPathComponent("files"))
        store.setTeacher("Prof. Dr. Muhammad Mohsin Aman")
        store.setUniversity("ABC University")
        if let id = try? store.add(info) {
            store.change(id, "A") { $0 = register(students: 30, weeks: 5, longName: false) }
            store.setOpenSection(id, "A")
        }
        return store
    }
}
#endif
