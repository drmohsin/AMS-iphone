import SwiftUI

/// One mark a week for each student, 0 until the teacher gives another.
struct PerformanceView: View {
    let course: Course
    @Binding var place: Place
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var desk: Desk
    @State private var query = ""
    @State private var question: Question?
    @State private var record: Student?

    private var register: Register { course[place.section] }
    private var week: Int { place.week }
    private var locked: Bool { register.isPerformanceLocked(week) }
    private var marked: Int { register.performanceCount(week) }

    var body: some View {
        List {
            Section {
                SectionPicker(course: course, place: $place)
                weekRow.controlRow()
                if !register.students.isEmpty {
                    actions.controlRow()
                    if !locked { Button("Save and lock performance", action: askLock).buttonStyle(Chip(on: true)).controlRow() }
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

    private var status: String {
        let start = "Section \(place.section), Week \(week):  "
        if marked == 0 { return start + "not saved yet. Everyone has 0 unless you give another mark." }
        let above = register.students.filter { ($0.performance[week] ?? 0) > 0 }.count
        let blank = register.students.count - marked
        return start + "\(above) above 0" + (blank == 0 ? "" : "  ·  \(blank) not marked")
            + (locked ? "  (saved and locked, cannot be edited)" : "  (saved)")
    }

    private var weekRow: some View {
        HStack {
            Button { place.week -= 1 } label: { Image(systemName: "chevron.left") }
                .buttonStyle(Chip()).frame(width: 56).disabled(week == 1).accessibilityLabel("Previous week")
            Menu {
                Picker("Week", selection: $place.week) {
                    ForEach(1...Register.weeks, id: \.self) { w in Text(weekName(w)).tag(w) }
                }
            } label: {
                Text("Week \(week)" + (locked ? " 🔒" : "") + " ▾")
            }
            .menuStyle(.button).buttonStyle(Chip())
            Button { place.week += 1 } label: { Image(systemName: "chevron.right") }
                .buttonStyle(Chip()).frame(width: 56).disabled(week == Register.weeks).accessibilityLabel("Next week")
        }
    }

    private func weekName(_ w: Int) -> String {
        "Week \(w)" + (register.isPerformanceLocked(w) ? "  (locked)" : register.performanceCount(w) > 0 ? "  (marked)" : "")
    }

    private var actions: some View {
        HStack {
            if !locked && marked < register.students.count {
                Button(marked == 0 ? "Save marks" : "Give the rest 0") { edit { $0.markRestZero(week) } }
                    .buttonStyle(Chip(on: true, color: .good))
            }
            if !locked && marked > 0 { Button("Clear this week", action: askClear).buttonStyle(Chip()) }
            Menu {
                Button("PDF report") { report(.performancePdf) }
                Button("Excel file") { report(.performanceExcel) }
                Button("Word report") { report(.performanceWord) }
            } label: {
                Text("Report")
            }
            .menuStyle(.button).buttonStyle(Chip()).disabled(register.markedWeeks.isEmpty)
        }
    }

    private func report(_ kind: ReportKind) { desk.make(kind, store.reporter(course.id, section: place.section)) }

    private func askClear() {
        let w = week
        question = Question(title: "Clear the marks of Week \(w)?",
                            text: "This week will not count in the total. Attendance is not changed.", action: "Clear") {
            edit { $0.clearPerformance(w) }
        }
    }

    private func askLock() {
        let w = week
        let blank = register.students.count - marked
        let now = marked == 0 ? "All \(blank) students have 0"
            : "\(marked) students marked" + (blank == 0 ? "" : ", \(blank) not marked")
        question = Question(title: "Save and lock performance?", text: "Section \(place.section), Week \(w)\n\(now)\n\n"
            + "The performance marks cannot be edited after they are submitted. Please check them first.",
                            action: "Save and lock", destructive: false) { edit { $0.lockPerformance(w) } }
    }

    private func row(_ s: Student) -> some View {
        let shown = marked == 0 ? 0 : s.performance[week]
        return VStack(spacing: 6) {
            Button { record = s } label: {
                HStack {
                    StudentNames(student: s)
                    if !s.performance.isEmpty {
                        Text("Total \(s.performanceTotal) / \(s.performanceOutOf)").font(.footnote).foregroundColor(.secondary)
                    }
                }
            }
            .buttonStyle(.borderless)
            HStack(spacing: 6) {
                ForEach(0...Register.maxPerformance, id: \.self) { mark in
                    Button(String(mark)) { edit { $0.takePerformance(s.id, week, mark) } }
                        .buttonStyle(Chip(on: shown == mark, color: .good))
                        .disabled(locked)
                        .accessibilityLabel("\(s.name), mark \(mark)")
                        .accessibilityAddTraits(shown == mark ? .isSelected : [])
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }
}
