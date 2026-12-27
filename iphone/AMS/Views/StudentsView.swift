import SwiftUI

struct StudentsView: View {
    let course: Course
    @Binding var place: Place
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var desk: Desk
    @State private var query = ""
    @State private var editing: Editing?

    private struct Editing: Identifiable {
        let id = UUID()
        /// nil adds a new one.
        var student: Student?
    }

    var body: some View {
        let r = course[place.section]
        List {
            Section {
                SectionPicker(course: course, place: $place)
                HStack {
                    Button("Upload Excel") { desk.startImport(place.section) }.buttonStyle(Chip())
                    Button("Add student") { editing = Editing() }.buttonStyle(Chip())
                }
                .controlRow()
                if !r.takenClasses.isEmpty || !r.markedWeeks.isEmpty {
                    Button("Report of all students (PDF)") { desk.make(.students, store.reporter(course.id, section: place.section)) }
                        .buttonStyle(Chip()).controlRow()
                }
            }
            Section {
                if !r.students.isEmpty { SearchField(query: $query) }
                let found = r.students.filter { $0.matches(query) }
                if found.isEmpty { EmptyLine(hasStudents: !r.students.isEmpty) }
                ForEach(found) { s in
                    Button { editing = Editing(student: s) } label: { StudentNames(student: s) }
                }
            } header: {
                Text("Section \(place.section): \(r.students.count) students. Tap one to edit or remove.").textCase(nil).font(.footnote)
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .sheet(item: $editing) { StudentForm(course: course.id, section: place.section, student: $0.student) }
        .onChange(of: place.section) { _ in query = "" }
    }
}

private struct StudentForm: View {
    let course: Int
    let section: String
    let student: Student?
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var enrolment: String
    @State private var roll: String
    @State private var question: Question?

    init(course: Int, section: String, student: Student?) {
        self.course = course
        self.section = section
        self.student = student
        _name = State(initialValue: student?.name ?? "")
        _enrolment = State(initialValue: student?.enrolment ?? "")
        _roll = State(initialValue: student?.roll ?? "")
    }

    var body: some View {
        FormSheet(title: student == nil ? "Add student" : "Edit student", save: {
            try store.change(course, section) { r in
                if let s = student {
                    try r.edit(s.id, name: name, enrolment: enrolment, roll: roll)
                } else {
                    try r.add(name: name, enrolment: enrolment, roll: roll)
                }
            }
        }) {
            Section("Name") { TextField("Name", text: $name).textInputAutocapitalization(.words).autocorrectionDisabled() }
            Section {
                TextField("Enrolment number", text: $enrolment).textInputAutocapitalization(.characters).autocorrectionDisabled()
            } header: {
                Text("Enrolment No")
            } footer: {
                Text("No enrolment number yet? Type the roll number here too.")
            }
            Section("Roll No (optional)") {
                TextField("Roll number", text: $roll).textInputAutocapitalization(.characters).autocorrectionDisabled()
            }
            if let s = student {
                Button("Remove student", role: .destructive) {
                    question = Question(title: "Remove \(s.name)?", text: "All attendance and performance marks of this student are "
                        + "removed too, also the locked ones.", action: "Remove") {
                            store.change(course, section) { $0.remove(s.id) }
                            dismiss()
                        }
                }
            }
        }
        .ask($question)
    }
}
