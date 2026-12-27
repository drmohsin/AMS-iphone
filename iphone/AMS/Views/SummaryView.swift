import SwiftUI

struct SummaryView: View {
    let course: Course
    @Binding var place: Place
    let openClass: (Int) -> Void
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var desk: Desk
    @State private var byClass = false
    @State private var query = ""
    @State private var record: Student?
    @State private var sheet: SummarySheet?
    @State private var chosen = SendChoice()
    /// Set in a sheet, done after it has closed.
    @State private var next: SummarySheet?

    private enum SummarySheet: Int, Identifiable {
        case limit, email, send, mail
        var id: Int { rawValue }
    }

    private var register: Register { course[place.section] }
    private var perWeek: Int { course.info.perWeek }
    private var hasReport: Bool { !register.takenClasses.isEmpty || !register.markedWeeks.isEmpty }

    var body: some View {
        List {
            Section {
                SectionPicker(course: course, place: $place)
                HStack {
                    Button("Excel file") { if let url = store.updateExcel(course.id) { desk.preview = url } }
                        .buttonStyle(Chip()).disabled(course.usedSections.isEmpty)
                    Button("PDF report") { report(.pdf) }.buttonStyle(Chip()).disabled(!hasReport)
                    Button("Word report") { report(.word) }.buttonStyle(Chip()).disabled(!hasReport)
                }
                .controlRow()
                Button("Send Report") { sheet = store.settings.email.isEmpty ? .email : .send }
                    .buttonStyle(Chip(on: true, color: .good)).disabled(!hasReport).controlRow()
                Picker("Show", selection: $byClass) {
                    Text("By student").tag(false)
                    Text("By class").tag(true)
                }
                .pickerStyle(.segmented).controlRow()
            }
            if byClass { classes } else { students }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .sheet(item: $record) { RecordView(course: course, section: place.section, student: $0) }
        .sheet(item: $sheet, onDismiss: afterSheet) { show($0) }
        .onChange(of: place.section) { _ in query = "" }
    }

    private func report(_ kind: ReportKind) { desk.make(kind, store.reporter(course.id, section: place.section)) }

    // MARK: Lists

    @ViewBuilder private var students: some View {
        let r = register
        let limit = store.settings.limit
        Section {
            if !r.students.isEmpty { SearchField(query: $query) }
            let found = r.students.filter { $0.matches(query) }
            if found.isEmpty { EmptyLine(hasStudents: !r.students.isEmpty) }
            ForEach(found) { s in
                Button { record = s } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            StudentNames(student: s)
                            Text(s.marked == 0 ? "No classes marked yet" : "Present \(s.present) of \(s.marked) classes")
                                .font(.footnote).foregroundColor(.secondary)
                            if !s.performance.isEmpty {
                                Text("Performance \(s.performanceTotal) of \(s.performanceOutOf)").font(.footnote).foregroundColor(.secondary)
                            }
                        }
                        percent(s.percentText, low: s.isBelow(limit))
                    }
                }
            }
        } header: {
            HStack {
                Text("Section \(place.section): \(r.takenClasses.count) of \(Register.weeks * perWeek) classes taken  ·  "
                     + "\(r.students.filter { $0.isBelow(limit) }.count) below \(limit)%\nTap a student to see every class.")
                Spacer()
                Button("Change limit") { sheet = .limit }
            }
            .textCase(nil).font(.footnote)
        }
    }

    private var classes: some View {
        let r = register
        return Section {
            ForEach(1...Register.weeks, id: \.self) { w in
                ForEach(1...perWeek, id: \.self) { n in
                    let i = Register.index(week: w, classNo: n)
                    let present = r.count(.present, in: i)
                    let absent = r.count(.absent, in: i)
                    Button { openClass(i) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Register.className(i, perWeek: perWeek) + (r.isTaken(i) ? "  ·  " + (r.date(i)?.text ?? "") : ""))
                                    .foregroundColor(.primary)
                                Text(r.isTaken(i) ? "\(present) present, \(absent) absent" : "Not taken yet")
                                    .font(.footnote).foregroundColor(.secondary)
                            }
                            Spacer()
                            percent(r.isTaken(i) ? Analytics.percent(100 * Double(present) / Double(present + absent)) : "", low: false)
                        }
                    }
                }
            }
        } header: {
            Text("Tap a class to see or change its marks.").textCase(nil).font(.footnote)
        }
    }

    private func percent(_ text: String, low: Bool) -> some View {
        VStack(alignment: .trailing) {
            Text(text.isEmpty ? "–" : text)
            if low { Text("Low") }
        }
        .font(.headline)
        .foregroundColor(low ? .warning : .primary)
    }

    // MARK: Sheets

    @ViewBuilder private func show(_ which: SummarySheet) -> some View {
        switch which {
        case .limit:
            TextSheet(title: "Low attendance limit", example: "Percent, 0 to 100", note: "Students below it are shown in red.",
                      keyboard: .numberPad, value: String(store.settings.limit)) { text in
                guard let n = Int(text.trimmed), (0...100).contains(n) else { throw UserError("Enter a number from 0 to 100.") }
                store.setLimit(n)
            }
        case .email:
            EmailSheet { next = .send }
        case .send, .mail:
            SendSheet(section: place.section, email: store.settings.email, chosen: $chosen) { next = .mail }
        }
    }

    private func afterSheet() {
        let now = next
        next = nil
        if now == .send && !store.settings.email.isEmpty { sheet = .send }
        if now == .mail {
            desk.prepareMail(chosen.kinds, store.reporter(course.id, section: place.section),
                             excel: chosen.excel ? store.updateExcel(course.id) : nil)
        }
    }
}

struct EmailSheet: View {
    var saved: () -> Void = {}
    @EnvironmentObject private var store: Store

    var body: some View {
        TextSheet(title: "Your email", example: "name@university.edu",
                  note: "Attendance and performance reports are addressed to it, for all your courses.",
                  keyboard: .emailAddress, capitals: .never, value: store.settings.email) {
            try store.setEmail($0)
            saved()
        }
    }
}

struct SendChoice {
    var pdf = true
    var word = true
    var excel = true
    var students = false

    var kinds: [ReportKind] {
        var all: [ReportKind] = []
        if pdf { all.append(.pdf) }
        if word { all.append(.word) }
        if students { all.append(.students) }
        return all
    }
}

private struct SendSheet: View {
    let section: String
    let email: String
    @Binding var chosen: SendChoice
    let go: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("PDF report with charts", isOn: $chosen.pdf)
                    Toggle("Word report", isOn: $chosen.word)
                    Toggle("Excel file of the course", isOn: $chosen.excel)
                    Toggle("Report of each student (PDF)", isOn: $chosen.students)
                } header: {
                    Text("Section \(section), to \(email)").textCase(nil)
                } footer: {
                    Text("Your email app opens with these files. Tap its Send button there.")
                }
            }
            .navigationTitle("Send Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") {
                        go()
                        dismiss()
                    }
                    .disabled(chosen.kinds.isEmpty && !chosen.excel)
                }
            }
        }
        .tint(.accent)
        .presentationDetents([.medium, .large])
    }
}
