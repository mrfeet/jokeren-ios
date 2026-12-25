import MessageUI
import SwiftUI

/// "Report a problem" as a section of a form or list. Opens an email to the support address with the report attached,
/// or the share sheet if Mail is not set up. Nothing is sent without the player.
struct ReportProblemSection: View {
    /// The game the report is about; nil in the overview, then only the settings go along.
    var game: Game?

    private enum Screen: Identifiable {
        case mail(ProblemReport)
        case share(ProblemReport, URL)

        var id: Int {
            switch self {
            case .mail: return 0
            case .share: return 1
            }
        }
    }

    @State private var screen: Screen?

    var body: some View {
        Section {
            Button(action: open) {
                Label(L.reportProblem, systemImage: "exclamationmark.bubble")
            }
            .sheet(item: $screen) { screen in
                switch screen {
                case .mail(let report):
                    MailView(report: report) { self.screen = nil }.ignoresSafeArea()
                case .share(let report, let url):
                    ShareView(report: report, file: url) { self.screen = nil }
                        .ignoresSafeArea()
                        .presentationDetents([.medium, .large])
                }
            }
        } footer: {
            Text(L.reportFooter(hasGame: game?.started == true, isOnline: game?.remote != nil,
                                hasMail: MFMailComposeViewController.canSendMail(), address: ProblemReport.address))
        }
    }

    /// The report is made now, so that it has the latest moves and settings.
    private func open() {
        let report = ProblemReport(game: game)
        if MFMailComposeViewController.canSendMail() {
            screen = .mail(report)
        } else if let url = try? report.write() {
            screen = .share(report, url)
        }
    }
}

/// The mail window of iOS, with everything filled in. The player sends it, or not.
private struct MailView: UIViewControllerRepresentable {
    let report: ProblemReport
    var onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = context.coordinator
        mail.setToRecipients([ProblemReport.address])
        mail.setSubject(report.subject)
        mail.setMessageBody(report.body, isHTML: false)
        mail.addAttachmentData(report.data, mimeType: "text/plain", fileName: report.fileName)
        return mail
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult,
                                   error: Error?) {
            onDone()
        }
    }
}

/// The share sheet, for a player who uses another app than Mail.
private struct ShareView: UIViewControllerRepresentable {
    let report: ProblemReport
    let file: URL
    var onDone: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let text = ShareText(text: L.reportShareText(ProblemReport.address) + "\n\n" + report.body, subject: report.subject)
        let share = UIActivityViewController(activityItems: [file, text], applicationActivities: nil)
        share.completionWithItemsHandler = { activity, completed, _, _ in
            // Without an activity the sheet itself was closed; after a cancelled one the player can pick another app.
            if completed || activity == nil { onDone() }
        }
        return share
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// The text next to the file, with a subject for mail apps.
private final class ShareText: NSObject, UIActivityItemSource {
    let text: String
    let subject: String

    init(text: String, subject: String) {
        self.text = text
        self.subject = subject
    }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { text }
    func activityViewController(_ controller: UIActivityViewController,
                                itemForActivityType type: UIActivity.ActivityType?) -> Any? {
        // Save to Files would otherwise make a second file of this text.
        type?.rawValue.contains("SaveToFiles") == true ? nil : text
    }
    func activityViewController(_ controller: UIActivityViewController,
                                subjectForActivityType type: UIActivity.ActivityType?) -> String { subject }
}
