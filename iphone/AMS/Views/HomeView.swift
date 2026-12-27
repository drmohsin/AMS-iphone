import PhotosUI
import SwiftUI

/// Welcome, the teacher's photo and all courses.
struct HomeView: View {
    @EnvironmentObject private var store: Store
    @State private var path: [Int] = []
    @State private var sheet: HomeSheet?
    @State private var question: Question?
    @State private var choosingPhoto = false
    @State private var choosingUniversity = false
    @State private var pickingPhoto = false
    @State private var pickingLogo = false
    @State private var photoItem: PhotosPickerItem?
    @State private var logoItem: PhotosPickerItem?

    private enum HomeSheet: Int, Identifiable {
        case name, university, course, camera, privacy
        var id: Int { rawValue }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section { title }
                Section { welcome }
                Section("My courses") { courses }
                Section {
                    Button("Privacy policy") { sheet = .privacy }.frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("AMS")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Int.self) { CourseView(id: $0) }
            .credit()
        }
        .sheet(item: $sheet) { show($0) }
        .ask($question)
        .tell($store.notice)
        .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
        .photosPicker(isPresented: $pickingLogo, selection: $logoItem, matching: .images)
        .onChange(of: photoItem) { item in
            load(item) { store.setPhoto($0) }
            photoItem = nil
        }
        .onChange(of: logoItem) { item in
            load(item) { store.setLogo($0) }
            logoItem = nil
        }
    }

    private var title: some View {
        HStack(spacing: 12) {
            if let logo = store.logo {
                Image(uiImage: logo).resizable().scaledToFit().frame(width: 52, height: 52)
                    .accessibilityLabel(store.settings.university.isEmpty ? "University logo" : store.settings.university)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("AMS: Attendance Management System").font(.headline)
                if !store.settings.university.isEmpty {
                    Text(store.settings.university).font(.subheadline).foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image("AppLogo").resizable().scaledToFit().frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
        }
    }

    private var welcome: some View {
        let named = !store.settings.teacher.isEmpty
        return VStack(spacing: 8) {
            Button { choosingPhoto = true } label: {
                Group {
                    if let photo = store.photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.fill").font(.system(size: 60)).foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(.secondarySystemFill))
                    }
                }
                .frame(width: 128, height: 128)
                .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.photo == nil ? "Add your photo" : "Your photo, change")
            Text("Welcome").foregroundColor(.secondary)
            if named { Text(store.settings.teacher).font(.title2.bold()).multilineTextAlignment(.center) }
            HStack {
                Button(store.photo == nil ? "Add photo" : "Change photo") { choosingPhoto = true }.buttonStyle(Chip())
                Button(named ? "Edit name" : "Enter your name") { sheet = .name }.buttonStyle(Chip(on: !named))
            }
            Button("University name and logo") { choosingUniversity = true }.buttonStyle(Chip())
        }
        .frame(maxWidth: .infinity)
        .confirmationDialog("Your photo", isPresented: $choosingPhoto) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Take photo") { sheet = .camera } }
            Button("Choose from gallery") { pickingPhoto = true }
            if store.photo != nil { Button("Remove photo", role: .destructive) { store.setPhoto(nil) } }
        }
        .confirmationDialog("University", isPresented: $choosingUniversity) {
            Button("Edit university name") { sheet = .university }
            Button("Choose logo from gallery") { pickingLogo = true }
            if store.logo != nil { Button("Show no logo") { store.setLogo(nil) } }
        }
    }

    @ViewBuilder private var courses: some View {
        if store.courses.isEmpty {
            Text("Add each course you teach this semester.").foregroundColor(.secondary)
        }
        Button("Add course") { sheet = .course }.buttonStyle(Chip(on: true))
        ForEach(store.courses.reversed()) { c in // the latest course first
            HStack {
                Button { path = [c.id] } label: { CourseCard(course: c) }.buttonStyle(.borderless)
                Button { askDelete(c) } label: { Image(systemName: "trash").foregroundColor(.warning).frame(width: 44, height: 44) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete \(c.info.name)")
            }
        }
    }

    private func askDelete(_ c: Course) { question = deleteQuestion(c, store) }

    @ViewBuilder private func show(_ which: HomeSheet) -> some View {
        switch which {
        case .name:
            TextSheet(title: "Your name", example: "For example Prof. Dr. Muhammad Mohsin Aman",
                      note: "Shown on this screen and in every Excel file and report.", value: store.settings.teacher) { store.setTeacher($0) }
        case .university:
            TextSheet(title: "University name", example: "The full name of your university",
                      note: "Leave it empty to show no name.", value: store.settings.university) { store.setUniversity($0) }
        case .course:
            CourseForm(existing: nil, latest: store.courses.last?.info) { path = try [store.add($0)] }
        case .camera:
            CameraView { store.setPhoto($0) }.ignoresSafeArea()
        case .privacy:
            PrivacyView()
        }
    }

    private func load(_ item: PhotosPickerItem?, _ use: @escaping (UIImage) -> Void) {
        guard let item = item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self), let picture = UIImage(data: data) {
                use(picture)
            } else {
                store.notice = Notice(title: "Picture not changed", text: "This picture could not be read. Please choose another one.")
            }
        }
    }
}

/// Always asks the teacher by name.
@MainActor func deleteQuestion(_ c: Course, _ store: Store) -> Question {
    var lines: [String] = [c.info.name]
    lines += c.info.details
    if !store.settings.teacher.isEmpty { lines.insert(store.settings.teacher + ", are you sure?\n", at: 0) }
    lines.append("\nAll its sections, students, attendance and performance marks are deleted from the app. This cannot be undone. "
        + "Its Excel file stays in the Files app.")
    return Question(title: "Delete this course?", text: lines.joined(separator: "\n"), action: "Delete") { store.delete(c.id) }
}

private struct CourseCard: View {
    let course: Course

    private var lines: [String] {
        let info = course.info
        let sections = course.usedSections
        let students = sections.reduce(0) { $0 + course[$1].students.count }
        var all: [String] = []
        let when = info.details.filter { $0 != info.department }
        if !when.isEmpty { all.append(when.joined(separator: "  ·  ")) }
        if !info.department.isEmpty { all.append(info.department) }
        all.append("Classes Per Week: \(info.perWeek)")
        if sections.isEmpty {
            all.append("No class lists yet")
        } else {
            let word = sections.count == 1 ? "Section" : "Sections"
            all.append("\(word) \(sections.joined(separator: ", "))  ·  \(students) students")
        }
        return all
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(course.info.name).font(.headline).foregroundColor(.primary)
            ForEach(lines, id: \.self) { Text($0).font(.footnote).foregroundColor(.secondary) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Adds or edits a course.
struct CourseForm: View {
    let existing: CourseInfo?
    let save: (CourseInfo) throws -> Void
    @State private var info: CourseInfo
    @State private var term: String
    @State private var year: String

    /// - Parameter latest: a new course starts with its semester, level and department
    init(existing: CourseInfo?, latest: CourseInfo?, save: @escaping (CourseInfo) throws -> Void) {
        self.existing = existing
        self.save = save
        var start = existing ?? CourseInfo()
        if existing == nil, let latest = latest {
            start.semester = latest.semester
            start.level = latest.level
            start.department = latest.department
        }
        let semester = start.semester.split(separator: " ").map(String.init)
        _info = State(initialValue: start)
        _term = State(initialValue: semester.first ?? "")
        _year = State(initialValue: semester.count > 1 ? semester[1] : String(Day().year))
    }

    var body: some View {
        FormSheet(title: existing == nil ? "Add course" : "Edit course", save: {
            var new = info
            new.semester = term.isEmpty ? "" : term + " " + year.trimmed
            try save(new)
        }) {
            Section("Course code") {
                TextField("For example EE-457", text: $info.code).textInputAutocapitalization(.characters).autocorrectionDisabled()
            }
            Section("Course title") {
                TextField("For example Power System Protection", text: $info.title).textInputAutocapitalization(.words)
            }
            Section("Semester") {
                Picker("Semester", selection: $term) { ForEach(CourseInfo.terms, id: \.self) { Text($0) } }.pickerStyle(.segmented)
                TextField("Year, for example 2027", text: $year).keyboardType(.numberPad)
            }
            Section("Batch") {
                TextField("For example 2022 or 2022-2023", text: $info.batch).keyboardType(.numbersAndPunctuation)
            }
            Section("Level") {
                Picker("Level", selection: $info.level) { ForEach(CourseInfo.levels, id: \.self) { Text($0) } }.pickerStyle(.segmented)
            }
            Section("Department") {
                TextField("For example Electrical Engineering", text: $info.department).textInputAutocapitalization(.words)
            }
            Section("Classes Per Week") {
                Picker("Classes Per Week", selection: $info.perWeek) {
                    ForEach(1...Register.maxPerWeek, id: \.self) { Text(String($0)) }
                }
                .pickerStyle(.segmented)
            }
        }
    }
}

private struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { Text(privacyPolicy).frame(maxWidth: .infinity, alignment: .leading).padding() }
                .navigationTitle("Privacy policy")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
