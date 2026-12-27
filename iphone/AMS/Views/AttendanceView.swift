import SwiftUI

struct AttendanceView: View {
    let course: Course
    @Binding var place: Place
    @EnvironmentObject private var store: Store
    @State private var query = ""
    @State private var question: Question?
    @State private var record: Student?

    private var register: Register { course[place.section] }
    private var perWeek: Int { course.info.perWeek }
    private var week: Int { Register.week(of: place.index) }
    private var classNo: Int { Register.classNo(of: place.index) }
    private var locked: Bool { register.isLocked(place.index) }
    private var taken: Bool { register.isTaken(place.index) }
    private var date: Day { register.date(place.index) ?? Day() }

    var body: some View {
        List {
            Section {
                SectionPicker(course: course, place: $place)
                weekRow.controlRow()
                if perWeek > 1 { classButtons.controlRow() }
                if !locked && !register.students.isEmpty {
                    actions.controlRow()
                    Button("Save and lock attendance", action: askLock).buttonStyle(Chip(on: true)).controlRow()
                }
            }
            Section {
                if !register.students.isEmpty { SearchField(query: $query) }
                let found = register.students.filter { $0.matches(query) }
                if found.isEmpty { EmptyLine(hasStudents: !register.students.isEmpty) }
                ForEach(found) { row($0) }
            } header: {
                Text(status).textCase(nil).font(.footnote)
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .ask($question)
        .sheet(item: $record) { RecordView(course: course, section: place.section, student: $0) }
        .onChange(of: place.section) { _ in query = "" }
    }

    private func edit(_ change: (inout Register) -> Void) { store.change(course.id, place.section, change) }

    private func tick(_ index: Int) -> String { register.isLocked(index) ? " 🔒" : register.isTaken(index) ? " ✓" : "" }

    private var status: String {
        let r = register
        let where_ = "Section \(place.section), \(Register.className(place.index, perWeek: perWeek)):  "
        if !taken { return where_ + "not saved yet. Everyone is present unless you mark them absent." }
        return where_ + counts(place.index) + (r.isLocked(place.index) ? "  (saved and locked, cannot be edited)" : "  (saved)")
    }

    private func counts(_ index: Int) -> String {
        let blank = register.count(nil, in: index)
        return "\(register.count(.present, in: index)) present, \(register.count(.absent, in: index)) absent"
            + (blank == 0 ? "" : ", \(blank) not marked")
    }

    // MARK: Week, date and classes

    private var weekRow: some View {
        HStack {
            Button { place.index -= Register.maxPerWeek } label: { Image(systemName: "chevron.left") }
                .buttonStyle(Chip()).frame(width: 44).disabled(week == 1).accessibilityLabel("Previous week")
            Menu {
                Picker("Week", selection: Binding(get: { week }, set: { place.index = Register.index(week: $0, classNo: classNo) })) {
                    ForEach(1...Register.weeks, id: \.self) { w in Text(weekName(w)).tag(w) }
                }
            } label: {
                Text("Week \(week)" + (perWeek == 1 ? tick(place.index) : "") + " ▾")
            }
            .menuStyle(.button).buttonStyle(Chip())
            Button { place.index += Register.maxPerWeek } label: { Image(systemName: "chevron.right") }
                .buttonStyle(Chip()).frame(width: 44).disabled(week == Register.weeks).accessibilityLabel("Next week")
            DatePicker("Date", selection: Binding(get: { date.date }, set: { new in edit { $0.setDate(place.index, Day(new)) } }),
                       displayedComponents: .date)
                .labelsHidden().disabled(locked)
        }
    }

    private func weekName(_ w: Int) -> String {
        let n = (1...perWeek).filter { register.isTaken(Register.index(week: w, classNo: $0)) }.count
        return "Week \(w)" + (n == 0 ? "" : "  (\(n) taken)")
    }

    private var classButtons: some View {
        let columns = perWeek == 4 ? 2 : min(3, perWeek)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns), spacing: 8) {
            ForEach(1...perWeek, id: \.self) { n in
                let index = Register.index(week: week, classNo: n)
                Button("Class \(n)" + tick(index)) { place.index = index }
                    .buttonStyle(Chip(on: n == classNo))
                    .accessibilityAddTraits(n == classNo ? .isSelected : [])
            }
        }
    }

    // MARK: Save, clear, copy and lock

    private var actions: some View {
        HStack {
            if !taken || register.count(nil, in: place.index) > 0 {
                Button(taken ? "Mark rest present" : "Save attendance") { edit { $0.markRestPresent(place.index) } }
                    .buttonStyle(Chip(on: true, color: .good))
            }
            if taken { Button("Clear this class", action: askClear).buttonStyle(Chip()) }
            if perWeek > 1 {
                Menu {
                    ForEach((1...perWeek).filter { $0 != classNo }, id: \.self) { n in
                        let from = Register.index(week: week, classNo: n)
                        Button("Class \(n):  " + (register.isTaken(from) ? counts(from) : "not taken yet")) { copy(from) }
                            .disabled(!register.isTaken(from))
                    }
                } label: {
                    Text("Copy attendance")
                }
                .menuStyle(.button).buttonStyle(Chip())
            }
        }
    }

    private func askClear() {
        let index = place.index
        question = Question(title: "Clear \(Register.className(index, perWeek: perWeek))?", text: "This class will count as not taken.",
                            action: "Clear") { edit { $0.clear(index) } }
    }

    private func copy(_ from: Int) {
        let to = place.index
        if !taken {
            edit { $0.copy(from: from, to: to) }
            return
        }
        question = Question(title: "Replace \(Register.className(to, perWeek: perWeek))?",
                            text: "Its marks are replaced with the marks of Class \(Register.classNo(of: from)). The date stays the same.",
                            action: "Replace") { edit { $0.copy(from: from, to: to) } }
    }

    private func askLock() {
        let index = place.index
        let day = date
        let now = taken ? counts(index) : "All \(register.students.count) students present"
        question = Question(title: "Save and lock attendance?",
                            text: "Section \(place.section), \(Register.className(index, perWeek: perWeek))\n\(day.text)\n\(now)\n\n"
                                + "The attendance cannot be edited after it is submitted. Please check it first.",
                            action: "Save and lock", destructive: false) {
            edit {
                $0.setDate(index, day)
                $0.lock(index)
            }
        }
    }

    // MARK: Students

    private func row(_ s: Student) -> some View {
        let shown = taken ? s.marks[place.index] : .present
        return HStack {
            Button { record = s } label: { StudentNames(student: s) }.buttonStyle(.borderless)
            ForEach(Mark.allCases, id: \.self) { mark in
                Button(mark.label) { edit { $0.take(s.id, place.index, mark) } }
                    .buttonStyle(Chip(on: shown == mark, color: mark == .present ? .good : .bad))
                    .frame(width: 76)
                    .disabled(locked)
                    .accessibilityLabel("\(s.name), \(mark.label)")
                    .accessibilityAddTraits(shown == mark ? .isSelected : [])
            }
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 12))
    }
}

/// Everything recorded about one student, the missed classes first.
struct RecordView: View {
    let course: Course
    let section: String
    let student: Student
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var desk: Desk
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let r = course[section]
        let s = r.students.first { $0.id == student.id } ?? student
        NavigationStack {
            List {
                Section {
                    StudentNames(student: s)
                    Text(s.marked == 0 ? "No classes marked yet" : "Present \(s.present) of \(s.marked) classes (\(s.percentText))")
                    if s.marked > 0 || !s.performance.isEmpty {
                        Button("PDF report") {
                            let reporter = store.reporter(course.id, section: section)
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { desk.make(.students, reporter, student: s) }
                        }
                    }
                }
                classes("Absent", r, r.takenClasses.filter { s.marks[$0] == .absent })
                classes("Present", r, r.takenClasses.filter { s.marks[$0] == .present })
                classes("Not marked, does not count", r, r.takenClasses.filter { s.marks[$0] == nil })
                if !s.performance.isEmpty {
                    Section("Performance: \(s.performanceTotal) of \(s.performanceOutOf) (average \(s.performanceAverage))") {
                        ForEach(s.performance.keys.sorted(), id: \.self) { w in
                            HStack {
                                Text("Week \(w)")
                                Spacer()
                                Text(String(s.performance[w] ?? 0))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Student record")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(.accent)
    }

    @ViewBuilder private func classes(_ title: String, _ r: Register, _ list: [Int]) -> some View {
        if !list.isEmpty {
            Section("\(title): \(list.count)") {
                ForEach(list, id: \.self) { i in
                    HStack {
                        Text(Register.className(i, perWeek: course.info.perWeek))
                        Spacer()
                        Text(r.date(i)?.text ?? "").foregroundColor(.secondary)
                    }
                }
            }
        }
    }
}
