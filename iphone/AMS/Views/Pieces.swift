import SwiftUI

extension Color {
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }

    /// Behind white text.
    static let brand = Color(red: 31 / 255, green: 78 / 255, blue: 121 / 255)
    static let good = Color(red: 27 / 255, green: 107 / 255, blue: 58 / 255)
    static let bad = Color(red: 183 / 255, green: 28 / 255, blue: 28 / 255)
    /// For text on the normal background.
    static let accent = adaptive(0x1F4E79, 0x8FC1EE)
    static let warning = adaptive(0xB71C1C, 0xFF8A80)
}

/// The rounded buttons of the app; the chosen one is filled.
struct Chip: ButtonStyle {
    var on = false
    var color = Color.brand

    func makeBody(configuration: Configuration) -> some View { ChipBody(configuration: configuration, on: on, color: color) }

    private struct ChipBody: View {
        let configuration: ButtonStyleConfiguration
        let on: Bool
        let color: Color
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(on ? .subheadline.weight(.semibold) : .subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundColor(on ? .white : .primary)
                .background(on ? color : Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : (on ? 0.75 : 0.45))
        }
    }
}

/// Asks before something that cannot be undone.
struct Question: Identifiable {
    let id = UUID()
    var title: String
    var text: String
    var action: String
    var destructive = true
    var run: () -> Void
}

private func isSet<T>(_ value: Binding<T?>) -> Binding<Bool> {
    Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
}

extension View {
    func ask(_ question: Binding<Question?>) -> some View {
        alert(question.wrappedValue?.title ?? "", isPresented: isSet(question), presenting: question.wrappedValue) { q in
            Button("Cancel", role: .cancel) {}
            Button(q.action, role: q.destructive ? .destructive : nil) { q.run() }
        } message: { q in
            Text(q.text)
        }
    }

    func tell(_ notice: Binding<Notice?>) -> some View {
        alert(notice.wrappedValue?.title ?? "", isPresented: isSet(notice), presenting: notice.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { n in
            Text(n.text)
        }
    }

    /// The line at the bottom of every screen.
    func credit() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Text("Powered by Prof. Muhammad Mohsin Aman")
                .font(.caption2)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(.bar)
        }
    }

    /// A row of buttons inside a list.
    func controlRow() -> some View {
        listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
    }
}

struct SectionPicker: View {
    let course: Course
    @Binding var place: Place
    @EnvironmentObject private var store: Store

    var body: some View {
        Picker("Section", selection: Binding(get: { place.section }, set: { s in
            place = Place(course, section: s)
            store.setOpenSection(course.id, s)
        })) {
            ForEach(Course.sections, id: \.self) { s in
                Text(s).tag(s).accessibilityLabel("Section \(s)")
            }
        }
        .pickerStyle(.segmented)
        .controlRow()
    }
}

struct SearchField: View {
    @Binding var query: String

    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundColor(.secondary).accessibilityHidden(true)
            TextField("Search name or roll number", text: $query)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.secondary) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 40)
        .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 8))
        .controlRow()
    }
}

/// Name and numbers of a student.
struct StudentNames: View {
    let student: Student

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(student.name).foregroundColor(.primary)
            Text(student.numbers).font(.footnote).foregroundColor(.secondary)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Shown instead of the students when there is nobody to show.
struct EmptyLine: View {
    let hasStudents: Bool

    var body: some View {
        Text(hasStudents ? "No student found." : "No students yet. Upload the class list in Setup.")
            .foregroundColor(.secondary)
            .listRowSeparator(.hidden)
    }
}

/// A form in a sheet that stays open and tells what is wrong.
struct FormSheet<Content: View>: View {
    let title: String
    let save: () throws -> Void
    @ViewBuilder let content: Content
    @State private var mistake = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if !mistake.isEmpty { Text(mistake).foregroundColor(.warning) }
                content
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try save()
                            dismiss()
                        } catch {
                            mistake = error.localizedDescription
                        }
                    }
                }
            }
        }
        .tint(.accent)
    }
}

/// One line of text with an explanation.
struct TextSheet: View {
    let title: String
    let example: String
    let note: String
    var keyboard = UIKeyboardType.default
    var capitals = TextInputAutocapitalization.words
    @State var value: String
    let save: (String) throws -> Void

    var body: some View {
        FormSheet(title: title, save: { try save(value) }) {
            Section {
                TextField(example, text: $value)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(capitals)
                    .autocorrectionDisabled()
            } footer: {
                Text(note)
            }
        }
        .presentationDetents([.medium])
    }
}
