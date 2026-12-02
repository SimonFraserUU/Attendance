import AppKit
import Foundation

enum OutlookEmailSender {
    private static let outlookBundleIdentifier = "com.microsoft.Outlook"

    static var isAvailable: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: outlookBundleIdentifier) != nil
    }

    static func send(_ messages: [OutlookEmailMessage]) throws {
        for (index, message) in messages.enumerated() {
            do {
                try send(message)
            } catch {
                throw OutlookEmailSenderError.failed(
                    sentCount: index,
                    totalCount: messages.count,
                    detail: error.localizedDescription
                )
            }
        }
    }

    static func createDraft(_ message: OutlookEmailMessage, attachmentURL: URL) throws {
        let source = OutlookAppleScript.draftMessageSource(for: message, attachmentURL: attachmentURL)
        do {
            try execute(source)
        } catch {
            throw OutlookEmailSenderError.draftFailed(error.localizedDescription)
        }
    }

    static func createDraft(_ message: OutlookEmailMessage, pdfData: Data) throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("AttendanceTracker-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        let file = folder.appendingPathComponent("Student Attendance.pdf")
        do {
            try pdfData.write(to: file, options: .atomic)
            try createDraft(message, attachmentURL: file)
        } catch {
            let original = error
            do {
                try FileManager.default.removeItem(at: folder)
            } catch {
                throw OutlookEmailSenderError.cleanupFailed(folder.path, "\(original.localizedDescription) Cleanup error: \(error.localizedDescription)")
            }
            throw original
        }
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            throw OutlookEmailSenderError.cleanupFailed(folder.path, "The Outlook draft was created, but the temporary PDF could not be removed: \(error.localizedDescription)")
        }
    }

    private static func send(_ message: OutlookEmailMessage) throws {
        do {
            try execute(OutlookAppleScript.sendMessageSource(for: message))
        } catch {
            throw OutlookEmailSenderError.couldNotPrepareScript(error.localizedDescription)
        }
    }

    private static func execute(_ source: String) throws {
        guard let script = NSAppleScript(source: source) else {
            throw OutlookEmailSenderError.scriptFailure("The Outlook script could not be created.")
        }
        var errorInfo: NSDictionary?
        guard script.compileAndReturnError(&errorInfo) else {
            throw OutlookEmailSenderError.scriptFailure(errorMessage(in: errorInfo))
        }
        errorInfo = nil
        _ = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            throw OutlookEmailSenderError.scriptFailure(errorMessage(in: errorInfo))
        }
    }

    private static func errorMessage(in errorInfo: NSDictionary?) -> String {
        errorInfo?["NSAppleScriptErrorMessage"] as? String ?? "Microsoft Outlook did not accept the send request."
    }
}

private enum OutlookEmailSenderError: LocalizedError {
    case couldNotPrepareScript(String)
    case scriptFailure(String)
    case draftFailed(String)
    case cleanupFailed(String, String)
    case failed(sentCount: Int, totalCount: Int, detail: String)

    var errorDescription: String? {
        switch self {
        case .couldNotPrepareScript(let detail):
            return "Could not send email through Microsoft Outlook. If macOS asks for permission, allow Attendance Tracker to control Outlook in System Settings > Privacy & Security > Automation. \(detail)"
        case .scriptFailure(let detail):
            return detail
        case .draftFailed(let detail):
            return "Could not create the complete Outlook draft. Check Outlook for a partial draft before retrying. If prompted, allow Attendance Tracker to control Outlook in System Settings > Privacy & Security > Automation. \(detail)"
        case .cleanupFailed(let path, let detail):
            return "\(detail)\nRemove the temporary folder manually: \(path)"
        case .failed(let sentCount, let totalCount, let detail):
            if sentCount == 0 {
                return "Outlook could not send any of the \(totalCount) emails. \(detail)"
            }
            return "Outlook stopped after confirming \(sentCount) of \(totalCount) emails. Check Outlook's Sent Items before retrying. \(detail)"
        }
    }
}
