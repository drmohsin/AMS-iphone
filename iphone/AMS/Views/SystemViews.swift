import MessageUI
import SwiftUI

/// An email with the reports; the teacher checks it and taps Send.
struct MailDraft: Identifiable {
    let id = UUID()
    var to: String
    var subject: String
    var text: String
    var files: [URL]
}

struct MailView: UIViewControllerRepresentable {
    let draft: MailDraft
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = context.coordinator
        mail.setToRecipients([draft.to])
        mail.setSubject(draft.subject)
        mail.setMessageBody(draft.text, isHTML: false)
        for url in draft.files {
            guard let data = try? Data(contentsOf: url) else { continue }
            mail.addAttachmentData(data, mimeType: MailView.type(url), fileName: url.lastPathComponent)
        }
        return mail
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator { dismiss() } }

    private static func type(_ url: URL) -> String {
        switch url.pathExtension {
        case "pdf": return "application/pdf"
        case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        default: return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        }
    }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            done()
        }
    }
}

struct SharedFiles: Identifiable {
    let id = UUID()
    var items: [Any]
}

/// The iPhone's own list of apps to send files with.
struct ShareView: UIViewControllerRepresentable {
    let files: SharedFiles

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: files.items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct CameraView: UIViewControllerRepresentable {
    let taken: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        if UIImagePickerController.isCameraDeviceAvailable(.front) { camera.cameraDevice = .front }
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator { picture in
            if let picture = picture { taken(picture) }
            dismiss()
        }
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
