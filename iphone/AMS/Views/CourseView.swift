import MessageUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// What the teacher is looking at in a course.
struct Place: Equatable {
    var section = "A"
    /// See Register.index.
    var index = 0
    /// The week of the Performance tab: the one of the last class.
    var week = 1

    init() {}

    init(_ course: Course, section: String) {
        self.section = section
        let r = course[section]
        index = r.nextClass(perWeek: course.info.perWeek)
        week = r.takenClasses.last.map { Register.week(of: $0) } ?? 1
    }
}

/// Makes files and shows, shares or emails them, and reads class lists.
@MainActor
final class Desk: ObservableObject {
    @Published var busy = false
    @Published var preview: URL?
    @Published var notice: Notice?
    @Published var question: Question?
    @Published var mail: MailDraft?
    @Published var share: SharedFiles?
    @Published var importing = false
    var importSection = "A"

    func make(_ kind: ReportKind, _ reporter: Reporter?, student: Student? = nil) {
        guard let reporter = reporter, !busy else { return }
        run {
            self.preview = try await Task.detached { try reporter.save(kind, student: student) }.value
        }
    }

    func prepareMail(_ kinds: [ReportKind], _ reporter: Reporter?, excel: URL?) {
        guard let reporter = reporter, !busy else { return }
        run {
            var files = try await Task.detached { try kinds.map { try reporter.save($0) } }.value
            if let excel = excel { files.append(excel) }
            let draft = MailDraft(
                to: reporter.settings.email,
                subject: "\(reporter.course.info.name), Section \(reporter.section): report of \(reporter.today.text)",
                text: "Attendance and class performance report\n\(reporter.about)\nSection \(reporter.section)\n\n"
                    + "Made with AMS: Attendance Management System",
                files: files)
            if MFMailComposeViewController.canSendMail() { self.mail = draft } else {
                self.question = Question(title: "Choose your email app", text: "The Mail app is not set up on this iPhone. In the next "
                    + "list choose Gmail, Outlook or another app, and enter \(draft.to) there.", action: "Continue", destructive: false) {
                        self.share = SharedFiles(items: draft.files)
                    }
            }
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        busy = true
        Task {
            do { try await work() } catch {
                notice = Notice(title: "Report not saved", text: "Check that the iPhone has free storage and try again.")
            }
            busy = false
        }
    }

    // MARK: Class lists

    static let listTypes: [UTType] = [UTType("org.openxmlformats.spreadsheetml.sheet"), UTType("com.microsoft.excel.xls"),
                                      .commaSeparatedText, .tabSeparatedText, .plainText].compactMap { $0 }

    func startImport(_ section: String) {
        importSection = section
        importing = true
    }

    func readList(_ result: Result<URL, Error>, _ store: Store, _ course: Int) {
        guard case .success(let url) = result else { return }
        let section = importSection
        Task {
            do {
                let list = try await Task.detached { () -> StudentList in
                    let allowed = url.startAccessingSecurityScopedResource()
                    defer { if allowed { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else {
                        throw UserError("The file could not be opened. Copy it to this iPhone and try again.")
                    }
                    if data.count > 5_000_000 { throw UserError("This file is too large for a class list.") }
                    return try StudentList.read(data)
                }.value
                offer(list, section, store, course)
            } catch {
                notice = Notice(title: "List not imported", text: error.localizedDescription)
            }
        }
    }

    private func offer(_ list: StudentList, _ section: String, _ store: Store, _ course: Int) {
        var lines: [String] = []
        for r in list.rows.prefix(3) {
            let roll = r.roll.isEmpty || r.roll == r.enrolment ? "" : "  ·  " + r.roll
            lines.append("\(r.name.isEmpty ? "(no name)" : r.name)\n\(r.enrolment)\(roll)\n")
        }
        if list.rows.count > 3 { lines.append("and \(list.rows.count - 3) more\n") }
        if !list.notes.isEmpty {
            lines.append("Please complete later in the Students tab:")
            lines.append(contentsOf: list.notes.prefix(5))
            lines.append("")
        }
        if !list.problems.isEmpty {
            lines.append("Rows that will be skipped: \(list.problems.count)")
            lines.append(contentsOf: list.problems.prefix(5))
        }
        let text = lines.joined(separator: "\n")
        if list.rows.isEmpty {
            notice = Notice(title: "No students found",
                            text: "The file needs the columns Student Name and Enrolment No (Roll No is optional).\n\n" + text)
            return
        }
        question = Question(title: "Import \(list.rows.count) students into Section \(section)?", text: text, action: "Import",
                            destructive: false) {
            do {
                var added = 0
                try store.change(course, section) { added = try $0.merge(list.rows) }
                self.notice = Notice(title: "List imported", text: "\(added) added, \(list.rows.count - added) already in the list.")
            } catch {
                self.notice = Notice(title: "List not imported", text: error.localizedDescription)
            }
        }
    }
}

extension Store {
    func change(_ id: Int, _ section: String, _ edit: (inout Register) throws -> Void) rethrows {
        try change(id) { try edit(&$0[section]) }
    }
}

/// The five tabs of one course.
struct CourseView: View {
    let id: Int
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var desk = Desk()
    @State private var tab = Page.attendance
    @State private var place = Place()
    @State private var started = false

    enum Page { case attendance, performance, students, summary, setup }

    var body: some View {
        if let course = store.course(id) {
            tabs(course)
                .navigationTitle(course.info.name)
                .navigationBarTitleDisplayMode(.inline)
                .onAppear { start(course) }
                .onChange(of: course.info.perWeek) { _ in place = Place(course, section: place.section) }
                .overlay { if desk.busy { ProgressView("Making the report…").padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
                .quickLookPreview($desk.preview)
                .fileImporter(isPresented: $desk.importing, allowedContentTypes: Desk.listTypes) { desk.readList($0, store, id) }
                .sheet(item: $desk.mail) { MailView(draft: $0).ignoresSafeArea() }
                .sheet(item: $desk.share) { ShareView(files: $0) }
                .ask($desk.question)
                .tell($desk.notice)
                .environmentObject(desk)
        } else {
            Color.clear.onAppear { dismiss() } // the course was deleted
        }
    }

    private func start(_ course: Course) {
        if started { return }
        started = true
        let first = course.usedSections.first
        place = Place(course, section: store.settings.openSection[id] ?? first ?? "A")
        if first == nil { tab = .setup }
    }

    private func tabs(_ course: Course) -> some View {
        TabView(selection: $tab) {
            AttendanceView(course: course, place: $place).credit()
                .tabItem { Label("Attendance", systemImage: "checkmark.square") }.tag(Page.attendance)
            PerformanceView(course: course, place: $place).credit()
                .tabItem { Label("Performance", systemImage: "star") }.tag(Page.performance)
            StudentsView(course: course, place: $place).credit()
                .tabItem { Label("Students", systemImage: "person.3") }.tag(Page.students)
            SummaryView(course: course, place: $place) { index in
                place.index = index
                tab = .attendance
            }
            .credit()
            .tabItem { Label("Summary", systemImage: "chart.bar") }.tag(Page.summary)
            SetupView(course: course).credit()
                .tabItem { Label("Setup", systemImage: "gearshape") }.tag(Page.setup)
        }
    }
}
