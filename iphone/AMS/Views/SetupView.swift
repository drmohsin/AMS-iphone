import SwiftUI

struct SetupView: View {
    let course: Course
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var desk: Desk
    @State private var editing = false
    @State private var enteringEmail = false
    @State private var question: Question?

    var body: some View {
        let info = course.info
        List {
            Section("Course") {
                field("Course title", info.title)
                field("Course code", info.code)
                field("Classes Per Week", String(info.perWeek))
                field("Semester", info.semester)
                field("Batch", info.batch)
                field("Level", info.level)
                field("Department", info.department)
                Button("Edit course") { editing = true }
            }
            Section("Reports") {
                field("Your email", store.settings.email)
                Button(store.settings.email.isEmpty ? "Enter email" : "Edit email") { enteringEmail = true }
            }
            Section {
                ForEach(Course.sections, id: \.self) { sectionRow($0) }
                Button("Download template", action: template)
            } header: {
                Text("Sections")
            } footer: {
                Text("Upload the Excel class list of each section you teach. No list yet? Download the template and fill it in.")
            }
            Section {
                Button("Delete this course", role: .destructive) { question = deleteQuestion(course, store) }
            }
        }
        .sheet(isPresented: $editing) {
            CourseForm(existing: info, latest: nil) { try store.edit(course.id, $0) }
        }
        .sheet(isPresented: $enteringEmail) { EmailSheet() }
        .ask($question)
    }

    private func field(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundColor(.secondary)
            Text(value.isEmpty ? "Not entered" : value).foregroundColor(value.isEmpty ? .secondary : .primary)
        }
        .accessibilityElement(children: .combine)
    }

    private func sectionRow(_ s: String) -> some View {
        let r = course[s]
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Section \(s)")
                Text(r.students.isEmpty ? "No students" : "\(r.students.count) students\n\(r.takenClasses.count) classes taken")
                    .font(.footnote).foregroundColor(.secondary)
            }
            Spacer()
            if !r.students.isEmpty {
                Button("Remove") { askRemove(s) }.buttonStyle(Chip()).frame(width: 84)
                    .accessibilityLabel("Remove list of Section \(s)")
            }
            Button("Upload Excel") { desk.startImport(s) }.buttonStyle(Chip()).frame(width: 116)
                .accessibilityLabel("Upload Excel list for Section \(s)")
        }
    }

    private func askRemove(_ s: String) {
        question = Question(title: "Remove the list of Section \(s)?", text: "Its students and all their attendance and performance "
            + "marks are deleted from the app and from the Excel file. This cannot be undone.", action: "Remove") {
                store.change(course.id) { $0.registers[s] = nil }
            }
    }

    private func template() {
        do {
            desk.preview = try store.saveTemplate()
        } catch {
            desk.notice = Notice(title: "Template not saved", text: "Check that the iPhone has free storage and try again.")
        }
    }
}
