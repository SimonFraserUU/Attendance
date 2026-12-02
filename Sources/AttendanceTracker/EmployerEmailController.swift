import AppKit
import PDFKit

@MainActor
final class EmployerEmailController: NSWindowController, NSWindowDelegate {
    private let store: AttendanceStore
    private let directory: EmployerDirectory
    private let company: String?
    private let reports: [AttendanceReport]
    private let contacts: [EmployerContactGroup]
    private let contactPicker = NSPopUpButton()
    private let reportPicker = NSPopUpButton()
    private let preview = PDFView()
    private let status = NSTextField(labelWithString: "")
    private let createButton = NSButton(title: "Create Outlook Draft", target: nil, action: nil)
    private let closeButton = NSButton(title: "Close", target: nil, action: nil)
    private var pdfData: Data?
    private var isCreating = false
    private var batchFinished = false

    init(company: String?, selectedContact: EmployerContactGroup?, directory: EmployerDirectory, store: AttendanceStore, selectedReportID: UUID?) {
        self.company = company
        self.directory = directory
        self.store = store
        self.reports = store.reports
        self.contacts = company.map { EmployerContactGroup.forCompany($0, students: directory.students) }
            ?? EmployerContactGroup.all(students: directory.students)
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 750),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Employer Attendance Email"
        panel.contentMinSize = NSSize(width: 720, height: 450)
        panel.isReleasedWhenClosed = false
        super.init(window: panel)
        panel.delegate = self

        for contact in contacts {
            let name = contact.contactName.isEmpty ? "Missing contact name" : contact.contactName
            let email = contact.email.isEmpty ? "Missing email" : contact.email
            let prefix = company == nil ? "\(contact.company) — " : ""
            contactPicker.addItem(withTitle: "\(prefix)\(name) — \(email) (\(contact.students.count) students)")
        }
        if let selectedContact, let index = contacts.firstIndex(of: selectedContact) {
            contactPicker.selectItem(at: index)
        }
        for report in reports {
            reportPicker.addItem(withTitle: "\(report.periodStart.formatted(date: .abbreviated, time: .omitted)) – \(report.periodEnd.formatted(date: .abbreviated, time: .omitted)) · imported \(report.importedAt.formatted(date: .abbreviated, time: .shortened))")
        }
        if let index = reports.firstIndex(where: { $0.id == selectedReportID }) {
            reportPicker.selectItem(at: index)
        }
        contactPicker.target = self
        contactPicker.action = #selector(updatePreview)
        reportPicker.target = self
        reportPicker.action = #selector(updatePreview)

        let title = NSTextField(labelWithString: company ?? "Email all employers")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byWordWrapping
        status.maximumNumberOfLines = 3
        let controls = NSStackView(views: [
            labeled("Contact", control: contactPicker),
            labeled("Attendance report", control: reportPicker)
        ])
        controls.orientation = .horizontal
        controls.alignment = .top
        controls.distribution = .fillEqually
        controls.spacing = 12

        preview.autoScales = true
        preview.displayMode = .singlePageContinuous
        preview.displayDirection = .vertical
        preview.wantsLayer = true
        preview.layer?.borderWidth = 1
        preview.layer?.borderColor = NSColor.separatorColor.cgColor

        createButton.target = self
        createButton.action = #selector(createDraft)
        createButton.title = company == nil ? "Create All Outlook Drafts" : "Create Outlook Draft"
        createButton.bezelStyle = .rounded
        closeButton.target = self
        closeButton.action = #selector(closePanel)
        closeButton.bezelStyle = .rounded
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let actions = NSStackView(views: [spacer, closeButton, createButton])
        actions.orientation = .horizontal
        actions.spacing = 8
        let stack = NSStackView(views: [title, controls, status, preview, actions])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            controls.widthAnchor.constraint(equalTo: stack.widthAnchor),
            status.widthAnchor.constraint(equalTo: stack.widthAnchor),
            preview.widthAnchor.constraint(equalTo: stack.widthAnchor),
            preview.heightAnchor.constraint(greaterThanOrEqualToConstant: 200),
            actions.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        panel.contentView = content
        panel.center()
        updatePreview()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func labeled(_ title: String, control: NSControl) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [label, control])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        control.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private var selection: (EmployerContactGroup, AttendanceReport)? {
        let contactIndex = contactPicker.indexOfSelectedItem
        let reportIndex = reportPicker.indexOfSelectedItem
        guard contacts.indices.contains(contactIndex), reports.indices.contains(reportIndex) else { return nil }
        return (contacts[contactIndex], reports[reportIndex])
    }

    private func sharedAddress(_ group: EmployerContactGroup) -> Bool {
        !group.email.isEmpty && contacts.contains {
            $0.email.caseInsensitiveCompare(group.email) == .orderedSame
                && $0.contactName.caseInsensitiveCompare(group.contactName) != .orderedSame
        }
    }

    @objc private func updatePreview() {
        pdfData = nil
        preview.document = nil
        createButton.isEnabled = false
        guard let (group, report) = selection else {
            status.stringValue = "Select a contact and attendance report."
            return
        }
        do {
            let data = try EmployerAttendancePDF.make(group: group, report: report)
            guard let document = PDFDocument(data: data), document.pageCount > 0 else {
                throw PreviewError.invalidPDF
            }
            pdfData = data
            preview.document = document
            if batchFinished {
                status.stringValue = "The batch has finished. Check Outlook before preparing another batch."
            } else if company == nil {
                let invalidCount = contacts.filter { !$0.hasValidRecipient }.count
                if invalidCount > 0 {
                    status.stringValue = "\(invalidCount) contacts need valid details. Create All will list them; no drafts will be created."
                } else if contacts.contains(where: sharedAddress) {
                    status.stringValue = "Different contact names share an email address. Review each recipient and PDF before creating drafts."
                } else {
                    status.stringValue = "Preview each contact’s PDF above. Create All prepares \(contacts.count) separate drafts; nothing is sent."
                }
                createButton.isEnabled = !isCreating
            } else if !group.hasValidRecipient {
                status.stringValue = "This contact needs a name and a valid email address. Correct the workbook and reimport it."
            } else if sharedAddress(group) {
                status.stringValue = "Warning: this email address is also listed for a different contact. Verify the recipient before creating a draft."
                createButton.isEnabled = true
            } else {
                status.stringValue = "Only this contact’s \(group.students.count) students are included. Students absent from the report are marked unavailable."
                createButton.isEnabled = true
            }
        } catch {
            status.stringValue = "Could not generate PDF: \(error.localizedDescription)"
        }
    }

    @objc private func createDraft() {
        guard !isCreating, !batchFinished, let (group, report) = selection, let pdfData else { return }
        do {
            try validateCurrentData(report)
        } catch {
            showError(error.localizedDescription)
            return
        }
        guard OutlookEmailSender.isAvailable else {
            showError("Microsoft Outlook is not installed or available.")
            return
        }
        let selectedContacts = company == nil ? contacts : [group]
        var drafts: [PreparedEmployerDraft]
        do {
            drafts = try EmployerDraftBatch.prepare(contacts: selectedContacts, report: report)
            if company != nil {
                let draft = drafts[0]
                drafts[0] = PreparedEmployerDraft(
                    company: draft.company, contactName: draft.contactName,
                    message: draft.message, pdfData: pdfData
                )
            }
        } catch {
            showError(error.localizedDescription)
            return
        }
        let alert = NSAlert()
        alert.messageText = company == nil ? "Create \(drafts.count) Outlook drafts?" : "Create an Outlook draft?"
        if company == nil {
            let warning = contacts.contains(where: sharedAddress)
                ? "Different contact names share an email address. Verify them before continuing.\n\n" : ""
            alert.informativeText = "\(warning)One separate draft and PDF will be created per contact. Review every recipient and attachment in Outlook before sending. Nothing will be sent automatically."
        } else {
            alert.informativeText = "Recipient: \(group.contactName) <\(group.email)>\nCompany: \(group.company)\nStudents: \(group.students.count)\n\n\(sharedAddress(group) ? "This address is shared by different contact names. Verify it carefully.\n\n" : "")Review the attached PDF and recipient in Outlook before sending. Nothing will be sent automatically."
        }
        alert.alertStyle = .informational
        alert.addButton(withTitle: company == nil ? "Create Drafts" : "Create Draft")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        isCreating = true
        createButton.isEnabled = false
        closeButton.isEnabled = false
        contactPicker.isEnabled = false
        reportPicker.isEnabled = false
        window?.standardWindowButton(.closeButton)?.isEnabled = false
        status.stringValue = "Creating Outlook drafts. Please wait."
        Task {
            do {
                try await EmployerDraftBatch.create(drafts, validate: {
                    try self.validateCurrentData(report)
                }, createDraft: { draft in
                    try await Task.detached {
                        try OutlookEmailSender.createDraft(draft.message, pdfData: draft.pdfData)
                    }.value
                })
                if self.company == nil {
                    let done = NSAlert()
                    done.messageText = "\(drafts.count) Outlook drafts created"
                    done.informativeText = "Review each recipient and attachment in Outlook. No emails were sent."
                    done.addButton(withTitle: "OK")
                    done.runModal()
                }
            } catch {
                self.showError(error.localizedDescription)
            }
            self.isCreating = false
            self.batchFinished = self.company == nil
            self.closeButton.isEnabled = true
            self.contactPicker.isEnabled = true
            self.reportPicker.isEnabled = true
            self.window?.standardWindowButton(.closeButton)?.isEnabled = true
            self.updatePreview()
        }
    }

    private func validateCurrentData(_ report: AttendanceReport) throws {
        let current = company.map { EmployerContactGroup.forCompany($0, students: directory.students) }
            ?? EmployerContactGroup.all(students: directory.students)
        guard store.storageError == nil, store.reports.contains(report), current == contacts else {
            throw PreviewError.changedData
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        !isCreating
    }

    @objc private func closePanel() {
        window?.close()
    }

    private func showError(_ detail: String) {
        let alert = NSAlert()
        alert.messageText = "Could not create employer draft"
        alert.informativeText = detail
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private enum PreviewError: LocalizedError {
        case invalidPDF
        case changedData

        var errorDescription: String? {
            switch self {
            case .invalidPDF: return "The generated PDF could not be opened."
            case .changedData: return "The employer or report data changed. Close this window and prepare a new preview."
            }
        }
    }
}
