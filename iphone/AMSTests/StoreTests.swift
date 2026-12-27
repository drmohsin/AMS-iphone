import PDFKit
import XCTest
@testable import AMS

@MainActor
final class StoreTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    private func open() -> Store { Store(folder: root.appendingPathComponent("data"), documents: root.appendingPathComponent("files")) }

    private var files: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("files").path)) ?? []).sorted()
    }

    func testEverythingIsThereAfterRestart() throws {
        let first = open()
        first.setTeacher(" Teacher ")
        try first.setEmail("t@example.edu")
        let id = try first.add(Demo.info)
        first.change(id, "C") { $0 = Demo.register(students: 45, weeks: 16) }
        first.change(id, "C") { $0.lock(3) }
        first.setLogo(UIGraphicsImageRenderer(size: CGSize(width: 900, height: 300)).image { _ in })
        let second = open()
        XCTAssertEqual(second.courses, first.courses)
        XCTAssertEqual(second.settings, first.settings)
        XCTAssertEqual(second.settings.teacher, "Teacher")
        XCTAssertTrue(second.courses[0]["C"].isLocked(3))
        XCTAssertEqual(second.logo?.size.width, 512)
        XCTAssertNil(second.notice)
    }

    func testCoursesKeepTheirOwnExcelFiles() throws {
        let store = open()
        let id = try store.add(Demo.info)
        XCTAssertThrowsError(try store.add(Demo.info))
        store.change(id, "A") { $0 = Demo.register(students: 3, weeks: 1) }
        store.finishExcel()
        XCTAssertEqual(files, ["EE-457 Power System Protection, Spring 2027, Batch 2022-2023.xlsx"])
        var info = Demo.info
        info.semester = "Fall 2027"
        try store.edit(id, info)
        store.finishExcel()
        XCTAssertEqual(files, ["EE-457 Power System Protection, Fall 2027, Batch 2022-2023.xlsx"])
        store.delete(id)
        XCTAssertTrue(store.courses.isEmpty)
        let again = try store.add(info)
        store.change(again, "A") { $0 = Demo.register(students: 2, weeks: 1) }
        store.finishExcel()
        XCTAssertEqual(files.count, 2) // the file of the deleted course was not overwritten
        store.change(again) { $0.registers["A"] = nil }
        store.finishExcel()
        XCTAssertEqual(files.count, 1)
    }

    func testFewerClassesPerWeekNeverHidesAttendance() throws {
        let store = open()
        let id = try store.add(Demo.info)
        store.change(id, "A") { $0 = Demo.register(students: 3, weeks: 1) }
        var info = Demo.info
        info.perWeek = 2
        XCTAssertThrowsError(try store.edit(id, info)) { XCTAssertTrue($0.localizedDescription.contains("Clear that class first")) }
        store.change(id, "A") { $0.lock(2) }
        XCTAssertThrowsError(try store.edit(id, info)) { XCTAssertTrue($0.localizedDescription.contains("at least 3")) }
    }

    func testDamagedFileIsKept() throws {
        let id = try open().add(Demo.info)
        let file = root.appendingPathComponent("data/course-\(id).json")
        try Data("damaged".utf8).write(to: file)
        let store = open()
        XCTAssertTrue(store.courses.isEmpty)
        XCTAssertNotNil(store.notice)
        let names = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("data").path)
        XCTAssertTrue(names.contains { $0.hasPrefix("course-\(id).json.damaged") })
    }

    /// Also attaches the files, so that they can be opened in Excel, Word and a PDF reader.
    func testAllReports() throws {
        let store = open()
        store.setTeacher("Prof. Dr. Muhammad Mohsin Aman")
        store.setUniversity("ABC University")
        store.setLogo(UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200)).image { c in
            UIColor.systemGreen.setFill()
            c.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 200, height: 200))
        })
        let id = try store.add(Demo.info)
        store.change(id, "C") { $0 = Demo.register(students: 45, weeks: 16) }
        let reporter = try XCTUnwrap(store.reporter(id, section: "C"))
        let kinds: [ReportKind] = [.pdf, .word, .students, .performancePdf, .performanceWord, .performanceExcel]
        var saved = try kinds.map { try reporter.save($0) }
        saved.append(try reporter.save(.students, student: store.courses[0]["C"].students[3]))
        saved.append(try XCTUnwrap(store.updateExcel(id)))
        saved.append(try store.saveTemplate())
        XCTAssertEqual(Set(saved).count, 9)
        for url in saved { attach(try Data(contentsOf: url), url.lastPathComponent) }

        // One overview; 45 students need two pages and 48 classes two pages each; performance needs two.
        let pdf = try XCTUnwrap(PDFDocument(url: saved[0]))
        XCTAssertEqual(pdf.pageCount, 1 + 4 + 2)
        XCTAssertTrue(pdf.page(at: 0)?.string?.contains("Overall attendance") == true)
        XCTAssertEqual(PDFDocument(url: saved[2])?.pageCount, 45)
        XCTAssertEqual(PDFDocument(url: saved[3])?.pageCount, 1 + 2)
        XCTAssertEqual(PDFDocument(url: saved[6])?.pageCount, 1)
        for (file, page, name) in [(0, 0, "page-overview"), (0, 1, "page-attendance"), (0, 5, "page-performance"), (2, 3, "page-student")] {
            let page = try XCTUnwrap(PDFDocument(url: saved[file])?.page(at: page))
            let size = page.bounds(for: .mediaBox).size
            let picture = page.thumbnail(of: CGSize(width: size.width * 2, height: size.height * 2), for: .mediaBox)
            attach(try XCTUnwrap(picture.pngData()), name + ".png")
        }
        let word = try Zip.unpack(Data(contentsOf: saved[1]), limit: 50_000_000) { _ in true }
        XCTAssertEqual(word.keys.filter { $0.hasPrefix("word/media/") }.count, 3) // logo and two charts
        for (name, part) in word where !name.hasSuffix(".png") { XCTAssertNoThrow(try XMLNode.parse(part), name) }
    }

    func testReportOfOneClassAWeekWithoutPerformance() throws {
        let store = open()
        var info = Demo.info
        info.perWeek = 1
        let id = try store.add(info)
        store.change(id, "A") { r in
            r = Demo.register(students: 2, weeks: 1, perWeek: 1)
            r.clearPerformance(1)
        }
        let reporter = try XCTUnwrap(store.reporter(id, section: "A"))
        XCTAssertEqual(PDFDocument(data: reporter.make(.pdf))?.pageCount, 2)
        XCTAssertFalse(reporter.make(.word).isEmpty)
    }

    private func attach(_ data: Data, _ name: String) {
        let a = XCTAttachment(data: data, uniformTypeIdentifier: "public.data")
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
