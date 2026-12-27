import Combine
import UIKit

/// A short message for the teacher.
struct Notice: Identifiable {
    let id = UUID()
    var title: String
    var text: String
}

/// All courses, marks and settings. Every change is saved at once in the app's own folder on this iPhone.
@MainActor
final class Store: ObservableObject {
    /// In the order they were added.
    @Published private(set) var courses: [Course] = []
    @Published private(set) var settings = Settings()
    @Published private(set) var photo: UIImage?
    @Published private(set) var logo: UIImage?
    @Published var notice: Notice?

    private let folder: URL
    /// Shown in the Files app under "On My iPhone".
    let documents: URL
    private var waiting: [Int: Task<Void, Never>] = [:]

    private var settingsFile: URL { folder.appendingPathComponent("settings.json") }
    private var photoFile: URL { folder.appendingPathComponent("photo.jpg") }
    private var logoFile: URL { folder.appendingPathComponent("logo.png") }
    private func file(_ id: Int) -> URL { folder.appendingPathComponent("course-\(id).json") }

    init(folder: URL, documents: URL) {
        self.folder = folder
        self.documents = documents
        load()
    }

    convenience init() {
        let files = FileManager.default
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(folder: support.appendingPathComponent("AMS"), documents: files.urls(for: .documentDirectory, in: .userDomainMask)[0])
    }

    // MARK: Load and save

    private func load() {
        let files = FileManager.default
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try files.createDirectory(at: documents, withIntermediateDirectories: true)
            keepOutOfBackup(folder)
            keepOutOfBackup(documents)
        } catch {
            notSaved()
        }
        var damaged: [String] = []
        if let data = read(settingsFile, &damaged) {
            if let s = try? JSONDecoder().decode(Settings.self, from: data) { settings = s } else { setAside(settingsFile, &damaged) }
        }
        let names = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in names where url.lastPathComponent.fits("course-\\d+\\.json") {
            guard let data = read(url, &damaged) else { continue }
            if let c = try? JSONDecoder().decode(Course.self, from: data) { courses.append(c) } else { setAside(url, &damaged) }
        }
        courses.sort { $0.id < $1.id }
        photo = UIImage(contentsOfFile: photoFile.path)
        logo = UIImage(contentsOfFile: logoFile.path)
        if !damaged.isEmpty {
            notice = Notice(title: "Some data could not be read", text: "These files were not deleted: "
                + damaged.joined(separator: ", ") + ". The last Excel files are still in the Files app.")
        }
    }

    private func read(_ url: URL, _ damaged: inout [String]) -> Data? {
        if !FileManager.default.fileExists(atPath: url.path) { return nil }
        if let data = try? Data(contentsOf: url) { return data }
        setAside(url, &damaged)
        return nil
    }

    /// An unreadable file gets another name, so that it is never overwritten.
    private func setAside(_ url: URL, _ damaged: inout [String]) {
        let name = url.lastPathComponent + ".damaged-\(Int(Date().timeIntervalSince1970))"
        try? FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(name))
        damaged.append(name)
    }

    /// Student data stays on this iPhone and does not go to iCloud.
    private func keepOutOfBackup(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) {
        do {
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
        } catch {
            notSaved()
        }
    }

    private func notSaved() {
        notice = Notice(title: "Not saved", text: "The last change could not be saved. Check that the iPhone has free storage, "
            + "then make the change again.")
    }

    // MARK: Courses

    func course(_ id: Int) -> Course? { courses.first { $0.id == id } }

    private func check(_ info: CourseInfo, except id: Int?) throws -> CourseInfo {
        let info = try info.checked()
        if courses.contains(where: { $0.id != id && $0.info.sameCourse(info) }) {
            throw UserError("This course is already in your list. Change the semester, batch, level or department.")
        }
        return info
    }

    func add(_ info: CourseInfo) throws -> Int {
        let info = try check(info, except: nil)
        let course = Course(id: (courses.map { $0.id }.max() ?? 0) + 1, info: info)
        courses.append(course)
        write(course, to: file(course.id))
        return course.id
    }

    func edit(_ id: Int, _ info: CourseInfo) throws {
        let info = try check(info, except: id)
        if let problem = course(id)?.problem(withPerWeek: info.perWeek) { throw UserError(problem) }
        change(id) { $0.info = info }
    }

    func change(_ id: Int, _ edit: (inout Course) throws -> Void) rethrows {
        guard let at = courses.firstIndex(where: { $0.id == id }) else { return }
        var course = courses[at]
        try edit(&course)
        if course == courses[at] { return }
        courses[at] = course
        write(course, to: file(id))
        excelLater(id)
    }

    /// The Excel file stays in the Files app.
    func delete(_ id: Int) {
        finishExcel()
        do {
            try FileManager.default.removeItem(at: file(id))
        } catch {
            notSaved()
            return
        }
        courses.removeAll { $0.id == id }
        adjust {
            $0.openSection[id] = nil
            $0.excelNames[id] = nil
        }
    }

    // MARK: Settings and pictures

    private func adjust(_ edit: (inout Settings) -> Void) {
        var s = settings
        edit(&s)
        if s == settings { return }
        settings = s
        write(s, to: settingsFile)
    }

    func setTeacher(_ name: String) {
        adjust { $0.teacher = name.trimmed }
        for c in courses { excelLater(c.id) } // the name is in every Excel file
    }

    func setEmail(_ address: String) throws {
        let address = try Settings.checkedEmail(address)
        adjust { $0.email = address }
    }

    func setUniversity(_ name: String) { adjust { $0.university = name.trimmed } }
    func setLimit(_ percent: Int) { adjust { $0.limit = max(0, min(100, percent)) } }
    func setOpenSection(_ id: Int, _ section: String) { adjust { $0.openSection[id] = section } }

    /// - Parameter picture: nil removes the photo
    func setPhoto(_ picture: UIImage?) {
        photo = keep(picture?.fitted(640), as: photoFile) { $0.jpegData(compressionQuality: 0.85) }
    }

    func setLogo(_ picture: UIImage?) {
        logo = keep(picture?.fitted(512), as: logoFile) { $0.pngData() } // PNG keeps a clear background
    }

    private func keep(_ picture: UIImage?, as url: URL, _ encode: (UIImage) -> Data?) -> UIImage? {
        do {
            if let picture = picture, let data = encode(picture) {
                try data.write(to: url, options: .atomic)
            } else if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        } catch {
            notSaved()
        }
        return picture
    }

    // MARK: Excel file of each course

    /// Several quick taps make one update.
    private func excelLater(_ id: Int) {
        waiting[id]?.cancel()
        waiting[id] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if !Task.isCancelled { self?.updateExcel(id) }
        }
    }

    /// Does the waiting updates now, before the app goes to the background.
    func finishExcel() {
        for id in Array(waiting.keys) { updateExcel(id) }
    }

    /// Writes the Excel file with all sections; nil without students or if it could not be saved.
    @discardableResult
    func updateExcel(_ id: Int) -> URL? {
        waiting[id]?.cancel()
        waiting[id] = nil
        guard let course = course(id) else { return nil }
        let files = FileManager.default
        let old = settings.excelNames[id].map { documents.appendingPathComponent($0) }
        do {
            guard let data = ExcelFile.course(course, teacher: settings.teacher) else {
                // The last list was removed, so the names must not stay behind.
                if let old = old, files.fileExists(atPath: old.path) { try files.removeItem(at: old) }
                adjust { $0.excelNames[id] = nil }
                return nil
            }
            var url = documents.appendingPathComponent(course.info.fileName + ".xlsx")
            var n = 2
            // A file of another or a deleted course keeps its name.
            while url.lastPathComponent != old?.lastPathComponent && files.fileExists(atPath: url.path) {
                url = documents.appendingPathComponent("\(course.info.fileName) (\(n)).xlsx")
                n += 1
            }
            try data.write(to: url, options: .atomic)
            if let old = old, old.lastPathComponent != url.lastPathComponent, files.fileExists(atPath: old.path) {
                try files.removeItem(at: old)
            }
            adjust { $0.excelNames[id] = url.lastPathComponent }
            return url
        } catch {
            notice = Notice(title: "Excel file not updated", text: "Your marks are saved in the app. Check that the iPhone has "
                + "free storage; the Excel file is updated with the next change.")
            return nil
        }
    }

    /// An empty class list to fill in.
    func saveTemplate() throws -> URL {
        let url = documents.appendingPathComponent("Class list template.xlsx")
        try ExcelFile.template().write(to: url, options: .atomic)
        return url
    }

    func reporter(_ id: Int, section: String) -> Reporter? {
        guard let course = course(id) else { return nil }
        return Reporter(course: course, section: section, settings: settings, logo: logo,
                        folder: documents.appendingPathComponent("Reports"))
    }
}

extension UIImage {
    /// Upright, and no side longer than the given number of pixels.
    func fitted(_ side: CGFloat) -> UIImage {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let factor = min(1, side / max(pixels.width, pixels.height, 1))
        let target = CGSize(width: max(1, (pixels.width * factor).rounded()), height: max(1, (pixels.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
