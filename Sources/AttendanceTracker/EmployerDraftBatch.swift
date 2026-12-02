import Foundation
import PDFKit

struct PreparedEmployerDraft: Sendable {
    let company: String
    let contactName: String
    let message: OutlookEmailMessage
    let pdfData: Data
}

enum EmployerDraftBatch {
    static func prepare(contacts: [EmployerContactGroup], report: AttendanceReport) throws -> [PreparedEmployerDraft] {
        guard !contacts.isEmpty else { throw BatchError.noContacts }
        let invalid = contacts.filter { !$0.hasValidRecipient }
        guard invalid.isEmpty else {
            let details = invalid.map {
                "\($0.company): \($0.contactName.isEmpty ? "missing contact name" : $0.contactName) <\($0.email.isEmpty ? "missing email" : $0.email)>"
            }
            throw BatchError.invalidContacts(details)
        }
        let period = "\(report.periodStart.formatted(date: .abbreviated, time: .omitted)) – \(report.periodEnd.formatted(date: .abbreviated, time: .omitted))"
        return try contacts.map { group in
            guard let firstName = group.contactName.split(whereSeparator: \.isWhitespace).first else {
                throw BatchError.invalidContacts(["\(group.company): missing contact name <\(group.email)>"])
            }
            let pdf = try EmployerAttendancePDF.make(group: group, report: report)
            guard let document = PDFDocument(data: pdf), document.pageCount > 0 else {
                throw BatchError.invalidPDF(group.company, group.contactName)
            }
            return PreparedEmployerDraft(
                company: group.company,
                contactName: group.contactName,
                message: OutlookEmailMessage(
                    recipient: group.email,
                    subject: "Student attendance: \(period)",
                    body: "Hello \(firstName),\n\nPlease find attached the attendance data for your Degree Apprentices."
                ),
                pdfData: pdf
            )
        }
    }

    @MainActor
    static func create(
        _ drafts: [PreparedEmployerDraft],
        validate: () throws -> Void,
        createDraft: (PreparedEmployerDraft) async throws -> Void
    ) async throws {
        for (index, draft) in drafts.enumerated() {
            do {
                try validate()
                try await createDraft(draft)
            } catch {
                throw BatchError.interrupted(index, drafts.count, draft.company, draft.contactName, error.localizedDescription)
            }
        }
    }

    private enum BatchError: LocalizedError {
        case noContacts
        case invalidContacts([String])
        case invalidPDF(String, String)
        case interrupted(Int, Int, String, String, String)

        var errorDescription: String? {
            switch self {
            case .noContacts:
                return "There are no employer contacts to email."
            case .invalidContacts(let details):
                return "No drafts were created. Correct these contacts in the workbook and reimport it:\n\n" + details.joined(separator: "\n")
            case .invalidPDF(let company, let contact):
                return "Could not open the PDF for \(company) — \(contact). No drafts were created."
            case .interrupted(let count, let total, let company, let contact, let detail):
                return "Outlook completed \(count) of \(total) drafts before stopping at \(company) — \(contact). Check Outlook for completed or partial drafts before retrying.\n\n\(detail)"
            }
        }
    }
}
