import XCTest
@testable import AMS

final class CoreTests: XCTestCase {
    private func three() throws -> Register {
        var r = Register()
        try r.add(name: "Student 1", enrolment: "NED/1001/2023", roll: "EE-101")
        try r.add(name: "Student 2", enrolment: "NED/1002/2023", roll: "EE-102")
        try r.add(name: "Student 3", enrolment: "EE-103", roll: "EE-103")
        return r
    }

    func testFirstMarkRecordsTheClassWithEveryoneElsePresent() throws {
        var r = try three()
        XCTAssertFalse(r.isTaken(0))
        r.take(r.students[0].id, 0, .absent)
        XCTAssertEqual(r.count(.present, in: 0), 2)
        XCTAssertEqual(r.count(.absent, in: 0), 1)
        XCTAssertNotNil(r.date(0))
        r.clear(0)
        XCTAssertFalse(r.isTaken(0))
        XCTAssertNil(r.date(0))
    }

    func testLateStudentIsNotPenalised() throws {
        var r = try three()
        r.markRestPresent(0)
        r.take(r.students[0].id, 1, .absent)
        try r.add(name: "Late", enrolment: "9", roll: "")
        r.markRestPresent(2)
        XCTAssertEqual(r.students[3].percentText, "100%")
        XCTAssertEqual(r.students[0].percentText, "66.7%")
        XCTAssertTrue(r.students[0].isBelow(75))
        XCTAssertFalse(r.students[3].isBelow(75))
        XCTAssertEqual(r.count(nil, in: 0), 1)
    }

    func testCopyKeepsTheSourceAndTheDate() throws {
        var r = try three()
        r.take(r.students[1].id, 0, .absent)
        r.setDate(1, Day(year: 2027, month: 1, day: 6))
        r.copy(from: 0, to: 1)
        XCTAssertEqual(r.students[1].marks[1], .absent)
        XCTAssertEqual(r.date(1)?.text, "6 Jan 2027")
        r.take(r.students[1].id, 1, .present)
        XCTAssertEqual(r.students[1].marks[0], .absent)
    }

    func testLockedClassNeverChanges() throws {
        var r = try three()
        r.take(r.students[0].id, 0, .absent)
        r.setDate(0, Day(year: 2027, month: 1, day: 4))
        r.lock(0)
        let before = r
        r.take(r.students[0].id, 0, .present)
        r.markRestPresent(0)
        r.setDate(0, Day(year: 2028, month: 1, day: 1))
        r.clear(0)
        r.markRestPresent(1)
        let other = r.students.map { $0.marks[1] }
        r.copy(from: 1, to: 0)
        XCTAssertTrue(r.isLocked(0))
        XCTAssertEqual(r.date(0), before.date(0))
        XCTAssertEqual(r.students.map { $0.marks[0] }, before.students.map { $0.marks[0] })
        XCTAssertEqual(other, [.present, .present, .present])
        XCTAssertFalse(r.isLocked(1))
    }

    func testPerformanceStartsAtZeroAndCanBeLocked() throws {
        var r = try three()
        r.takePerformance(r.students[0].id, 2, 4)
        XCTAssertEqual(r.students.map { $0.performance[2] }, [4, 0, 0])
        r.takePerformance(r.students[0].id, 3, 9) // not a mark
        XCTAssertEqual(r.markedWeeks, [2])
        r.takePerformance(r.students[0].id, 5, 3)
        XCTAssertEqual(r.students[0].performanceAverage, "3.5")
        r.lockPerformance(2)
        r.takePerformance(r.students[0].id, 2, 1)
        r.clearPerformance(2)
        XCTAssertEqual(r.students[0].performance[2], 4)
        r.lockPerformance(6)
        XCTAssertEqual(r.performanceCount(6), 3)
        XCTAssertTrue(r.isPerformanceLocked(6))
    }

    func testNextClassFollowsTheNumberOfClassesTaught() throws {
        var r = try three()
        XCTAssertEqual(r.nextClass(perWeek: 3), 0)
        r.markRestPresent(0)
        XCTAssertEqual(r.nextClass(perWeek: 3), 1)
        r.markRestPresent(1)
        r.markRestPresent(Register.index(week: 2, classNo: 1))
        r.markRestPresent(Register.index(week: 2, classNo: 2))
        XCTAssertEqual(r.nextClass(perWeek: 3), Register.index(week: 3, classNo: 1))
    }

    func testStudentsAreCheckedAndMerged() throws {
        var r = try three()
        XCTAssertThrowsError(try r.add(name: "Copy", enrolment: " ned/1001/2023 ", roll: ""))
        XCTAssertThrowsError(try r.add(name: " ", enrolment: "7", roll: ""))
        r.markRestPresent(0)
        let added = try r.merge([
            .init(name: "Student One", enrolment: "NED/1001/2023", roll: "EE-101"),
            .init(name: "Student 3", enrolment: "NED/1003/2023", roll: "EE-103"), // now with an enrolment number
            .init(name: "", enrolment: "NED/1004/2023", roll: "EE-104")
        ])
        XCTAssertEqual(added, 1)
        XCTAssertEqual(r.students.map { $0.name }, ["Student One", "Student 2", "Student 3", "Name missing (NED/1004/2023)"])
        XCTAssertEqual(r.students[2].enrolment, "NED/1003/2023")
        XCTAssertEqual(r.students[2].marks[0], .present)
        XCTAssertTrue(r.students[0].matches("one 101"))
        XCTAssertFalse(r.students[0].matches("two"))
    }

    func testCourseDetailsAreChecked() throws {
        var info = Demo.info
        info.batch = "2022 – 2023"
        XCTAssertEqual(try info.checked().batch, "2022-2023")
        XCTAssertEqual(info.fileName.contains("/"), false)
        info.batch = "22"
        XCTAssertThrowsError(try info.checked())
        info = Demo.info
        info.semester = "Fall 27"
        XCTAssertThrowsError(try info.checked())
        info = Demo.info
        info.code = " "
        XCTAssertThrowsError(try info.checked())
        XCTAssertEqual(try Settings.checkedEmail(" a.b@neduet.edu.pk "), "a.b@neduet.edu.pk")
        for wrong in ["a", "a@b", "a@b.c, d@e.f", "a b@c.de"] { XCTAssertThrowsError(try Settings.checkedEmail(wrong), wrong) }
    }

    func testAnalytics() throws {
        var r = try three()
        r.take(r.students[0].id, 0, .absent)
        r.markRestPresent(1)
        r.takePerformance(r.students[1].id, 1, 5)
        let a = Analytics(r, limit: 75)
        XCTAssertEqual(Analytics.percent(a.attendance), "83.3%")
        XCTAssertEqual(a.classPercent.map { Analytics.number($0) }, ["66.7", "100"])
        XCTAssertEqual(a.inAttendanceBand, [1, 0, 0, 0, 2])
        XCTAssertEqual(a.inPerformanceBand, [2, 0, 0, 0, 1])
        XCTAssertEqual(a.low.map { $0.name }, ["Student 1"])
        XCTAssertEqual(a.best.map { $0.name }, ["Student 2"])
        XCTAssertEqual(Analytics.number(a.performance), "1.7")
    }

    // MARK: Class lists

    func testCsvListWithTitleQuotesAndMistakes() throws {
        let text = "EE-457;;\r\nS.No.;Student Name;Roll No;Enrolment No\r\n1;\"Khan; Ali\";EE-1;NED/1/2023\r\n2;Sara;EE-2;\r\n"
            + "3;Copy;EE-9;NED/1/2023\r\n4;Long;EE-4;1.23E+11\r\n5;;EE-5;NED/5/2023\r\n;;;\r\n"
        let list = try StudentList.read(Data(text.utf8))
        XCTAssertEqual(list.rows, [.init(name: "Khan; Ali", enrolment: "NED/1/2023", roll: "EE-1"),
                                   .init(name: "Sara", enrolment: "EE-2", roll: "EE-2"),
                                   .init(name: "", enrolment: "NED/5/2023", roll: "EE-5")])
        XCTAssertEqual(list.problems.count, 2)
        XCTAssertEqual(list.notes.count, 1)
    }

    func testOldExcelFileIsExplained() {
        XCTAssertThrowsError(try StudentList.read(Data([0xD0, 0xCF, 0x11, 0xE0]))) { XCTAssertTrue($0.localizedDescription.contains(".xls")) }
        XCTAssertThrowsError(try StudentList.read(Data([0x50, 0x4B, 3, 4, 1, 2, 3])))
    }

    /// The template of the Android app, filled in and saved by Excel: compressed, with shared texts and a long number.
    func testListSavedByExcel() throws {
        let url = try XCTUnwrap(Bundle(for: CoreTests.self).url(forResource: "saved-by-excel", withExtension: "xlsx"))
        let list = try StudentList.read(Data(contentsOf: url))
        XCTAssertEqual(list.rows, [.init(name: "Student 1", enrolment: "NED/1001/2023", roll: "EE-101"),
                                   .init(name: "Student 2", enrolment: "20210000123", roll: "EE-102"),
                                   .init(name: "Student 3", enrolment: "EE-103", roll: "EE-103")])
        XCTAssertTrue(list.problems.isEmpty)
    }

    func testOwnExcelFilesCanBeReadAgain() throws {
        XCTAssertTrue(try StudentList.read(ExcelFile.template()).rows.isEmpty)
        var c = Course(id: 1, info: Demo.info)
        c["C"] = Demo.register(students: 5, weeks: 2)
        let data = try XCTUnwrap(ExcelFile.course(c, teacher: "A & B <C>"))
        let sheets = try Xlsx.sheets(data)
        XCTAssertEqual(sheets.count, 2)
        XCTAssertEqual(sheets[0][1][0], "Course teacher: A & B <C>")
        XCTAssertEqual(sheets[0][3][4], "Week 1")
        XCTAssertEqual(sheets[0][4][5], "Class 2\n6 Jan\n2027")
        XCTAssertEqual(sheets[0][8][4], "A") // Student 4 misses the first weeks
        XCTAssertEqual(try StudentList.read(data).rows.count, 5)
    }

    func testZipFindsDamage() throws {
        let packed = Zip.pack([("a.txt", Data("hello".utf8))])
        XCTAssertEqual(try Zip.unpack(packed, limit: 100) { _ in true }, ["a.txt": Data("hello".utf8)])
        XCTAssertThrowsError(try Zip.unpack(packed, limit: 3) { _ in true })
        XCTAssertThrowsError(try Zip.unpack(packed.prefix(40), limit: 100) { _ in true })
        XCTAssertEqual(Zip.crc32(Data("123456789".utf8)), 0xCBF4_3926)
    }
}
