import Foundation
import PDFKit

@main
struct CSVImporterTests {
    @MainActor
    static func main() async throws {
        try parsesQuotedNamesAndCalculatesAttendance()
        try parsesAcademicReportMetadataAndTabSeparatedRows()
        try parsesStudentRoster()
        try decodesReportsSavedBeforeRosterFieldsExisted()
        try rejectsDuplicateRosterIDs()
        try exportsOnlyStudentsBelowThreshold()
        try excludesCOM668OnlyStudentsFromReports()
        try rejectsSpreadsheetWithoutReportPeriod()
        try rejectsDuplicateStudentNumbers()
        try rejectsAttendanceGreaterThanPossible()
        try exportsAReportThatCanBeImportedAgain()
        try parsesDemoAttendanceDataset()
        try rendersAttendanceEmailTemplatePlaceholders()
        try rendersEmailSubjectDatePlaceholders()
        try selectsReportsForAttendanceEmail()
        try parsesRosterNameForEmailPersonalization()
        try removesSingleLetterNameWords()
        try parsesForenamesFromWorkbookColumns()
        try importsEmployerWorkbookAndPersistsData()
        try rejectsInvalidEmployerRows()
        try matchesLatestEmployerAttendance()
        try createsContactSpecificAttendancePDF()
        try await preparesAndStopsEmployerDraftBatches()
        try generatesSafeOutlookMailMergeScripts()
        print("All 24 tests passed.")
    }

    @MainActor
    private static func preparesAndStopsEmployerDraftBatches() async throws {
        let students = [
            EmployerStudent(studentNumber: "1", name: "One, Alex", year: "Y1", company: "Beta",
                            contactName: "Alex Example", contactEmail: "alex@example.com"),
            EmployerStudent(studentNumber: "2", name: "Two, Sam", year: "Y2", company: "Alpha",
                            contactName: "Sam Example", contactEmail: "sam@example.com"),
            EmployerStudent(studentNumber: "3", name: "Three, Jo", year: "Y1", company: "beta",
                            contactName: "Alex Example", contactEmail: "ALEX@example.com"),
            EmployerStudent(studentNumber: "4", name: "Four, Pat", year: "Y1", company: "Beta",
                            contactName: "Pat", contactEmail: "alex@example.com")
        ]
        let groups = EmployerContactGroup.all(students: students)
        try expect(groups.count == 3 && groups[0].company == "Alpha", "Expected company and contact grouping in order.")
        try expect(groups[1].students.count == 2 && groups[2].students.count == 1,
                   "Expected different contacts at one company to remain separate.")
        let day = Date(timeIntervalSince1970: 1_759_276_800)
        let report = AttendanceReport(id: UUID(), importedAt: day, periodStart: day, periodEnd: day, students: [])
        let drafts = try EmployerDraftBatch.prepare(contacts: groups, report: report)
        try expect(drafts.count == 3, "Expected a draft per company and contact.")
        try expect(
            drafts[0].message.body == "Hello Sam,\n\nPlease find attached the attendance data for your Degree Apprentices.",
            "Expected the employer draft greeting to use the first name and the updated message."
        )
        try expect(drafts[1].message.body.hasPrefix("Hello Alex,\n"), "Expected the surname to be omitted from the greeting.")
        try expect(drafts[2].message.body.hasPrefix("Hello Pat,\n"), "Expected a single-word contact name to be retained.")
        let first = PDFDocument(data: drafts[0].pdfData)?.string ?? ""
        let second = PDFDocument(data: drafts[1].pdfData)?.string ?? ""
        try expect(first.contains("Two, Sam") && !first.contains("One, Alex"), "Expected the first contact's students only.")
        try expect(second.contains("One, Alex") && second.contains("Three, Jo") && !second.contains("Four, Pat"),
                   "Expected separate PDFs even when contacts share an email address.")
        for invalidEmail in ["a..b@example.com", "a@example..com", "a@-example.com"] {
            let invalidGroup = EmployerContactGroup(company: "Example", contactName: "Alex", email: invalidEmail, students: [])
            try expect(!invalidGroup.hasValidRecipient, "Expected malformed addresses to be rejected.")
        }
        let blankName = EmployerContactGroup(company: "Example", contactName: " \t ", email: "alex@example.com", students: [])
        try expect(!blankName.hasValidRecipient, "Expected whitespace-only contact names to be rejected.")

        let invalid = EmployerStudent(studentNumber: "5", name: "Invalid", year: "", company: "Gamma",
                                      contactName: "", contactEmail: "invalid")
        do {
            _ = try EmployerDraftBatch.prepare(contacts: EmployerContactGroup.all(students: students + [invalid]), report: report)
            throw TestFailure(description: "Expected invalid contacts to prevent the entire batch.")
        } catch is TestFailure {
            throw TestFailure(description: "Expected invalid contacts to prevent the entire batch.")
        } catch {
            try expect(error.localizedDescription.contains("No drafts were created") && error.localizedDescription.contains("Gamma"),
                       "Expected invalid contacts to be reported before creation.")
        }

        var attempted: [String] = []
        do {
            try await EmployerDraftBatch.create(drafts, validate: {}, createDraft: { draft in
                attempted.append(draft.contactName)
                if attempted.count == 2 { throw TestFailure(description: "Simulated Outlook failure") }
            })
            throw TestFailure(description: "Expected the batch to stop on an Outlook failure.")
        } catch is TestFailure {
            throw TestFailure(description: "Expected the batch to stop on an Outlook failure.")
        } catch {
            try expect(attempted.count == 2 && error.localizedDescription.contains("1 of 3"),
                       "Expected completed count and no attempts after the first failure.")
        }
        attempted.removeAll()
        do {
            try await EmployerDraftBatch.create(drafts, validate: {
                throw TestFailure(description: "Data changed")
            }, createDraft: { draft in
                attempted.append(draft.contactName)
            })
            throw TestFailure(description: "Expected changed data to stop the batch.")
        } catch is TestFailure {
            throw TestFailure(description: "Expected changed data to stop the batch.")
        } catch {
            try expect(attempted.isEmpty && error.localizedDescription.contains("0 of 3"),
                       "Expected changed data to prevent draft creation.")
        }
        var validated = 0
        try await EmployerDraftBatch.create(drafts, validate: {
            validated += 1
        }, createDraft: { draft in
            attempted.append(draft.contactName)
        })
        try expect(attempted.count == 3 && validated == 3, "Expected one validated draft per contact on success.")
    }

    private static func createsContactSpecificAttendancePDF() throws {
        let students = (0..<80).map { index in
            EmployerStudent(
                studentNumber: "S\(index)", name: String(format: "Named Student %03d", index),
                year: "Y1", company: "Example Co", contactName: index.isMultiple(of: 2) ? "Alex Contact" : "ALEX CONTACT",
                contactEmail: index.isMultiple(of: 2) ? "alex@example.com" : " ALEX@EXAMPLE.COM "
            )
        }
        let other = EmployerStudent(
            studentNumber: "OTHER", name: "Different Contact Student", year: "Y2", company: "Example Co",
            contactName: "Sam Contact", contactEmail: "alex@example.com"
        )
        let invalid = EmployerStudent(
            studentNumber: "INVALID", name: "Missing Address Student", year: "", company: "Example Co",
            contactName: "Invalid Contact", contactEmail: "bad@example.com,other@example.com"
        )
        let unrelated = EmployerStudent(
            studentNumber: "UNRELATED", name: "Other Company Student", year: "", company: "Other Co",
            contactName: "Alex Contact", contactEmail: "alex@example.com"
        )
        let groups = EmployerContactGroup.forCompany("example co", students: students + [other, invalid, unrelated])
        try expect(groups.count == 3, "Expected separate contacts, including distinct names at the same address.")
        guard let group = groups.first(where: { $0.contactName == "Alex Contact" }),
              let invalidGroup = groups.first(where: { $0.contactName == "Invalid Contact" }) else {
            throw TestFailure(description: "Expected both valid and invalid contact groups.")
        }
        try expect(group.students.count == 80 && group.hasValidRecipient, "Expected case-insensitive contact grouping.")
        try expect(!invalidGroup.hasValidRecipient, "Expected multiple addresses in a field to be rejected.")
        let day = Date(timeIntervalSince1970: 1_759_276_800)
        let report = AttendanceReport(
            id: UUID(), importedAt: day, periodStart: day, periodEnd: day,
            students: [AttendanceStudent(
                studentNumber: "s0", name: "Ignored report name", possibleAttendance: 10,
                totalAttendance: 8, authorisedAbsence: 1, unauthorisedAbsence: 1, suppliedPercentage: nil
            )]
        )
        let data = try EmployerAttendancePDF.make(group: group, report: report)
        guard let document = PDFDocument(data: data), let text = document.string else {
            throw TestFailure(description: "Expected a readable PDF with extractable text.")
        }
        try expect(document.pageCount > 1, "Expected a multi-page PDF for a large contact group.")
        try expect(text.contains("Named Student 000") && text.contains("Named Student 079"),
                   "Expected every student across PDF pages.")
        try expect(text.contains("Attendance: 8 of 10") && text.contains("Unavailable in this report"),
                   "Expected attendance and missing-report status in the PDF.")
        try expect(!text.contains("Different Contact Student") && !text.contains("Other Company Student"),
                   "The PDF must not contain students assigned to another contact or company.")
        try expect(!text.contains("S0"), "Student IDs should not be displayed in the PDF.")
        let duplicateReport = AttendanceReport(
            id: UUID(), importedAt: day, periodStart: day, periodEnd: day,
            students: report.students + [AttendanceStudent(
                studentNumber: " S0 ", name: "Ambiguous", possibleAttendance: 10,
                totalAttendance: 1, authorisedAbsence: 0, unauthorisedAbsence: 0, suppliedPercentage: nil
            )]
        )
        do {
            _ = try EmployerAttendancePDF.make(group: group, report: duplicateReport)
            throw TestFailure(description: "Expected ambiguous attendance IDs to be rejected.")
        } catch is TestFailure {
            throw TestFailure(description: "Expected ambiguous attendance IDs to be rejected.")
        } catch {
            try expect(error.localizedDescription.contains("more than one student"), "Expected a useful duplicate-ID error.")
        }
    }

    private static func matchesLatestEmployerAttendance() throws {
        func student(_ number: String, _ total: Double) -> AttendanceStudent {
            AttendanceStudent(
                studentNumber: number, name: "Example", possibleAttendance: 10,
                totalAttendance: total, authorisedAbsence: 0, unauthorisedAbsence: 0, suppliedPercentage: nil
            )
        }
        let earlier = Date(timeIntervalSince1970: 100)
        let later = Date(timeIntervalSince1970: 200)
        let oldReport = AttendanceReport(
            id: UUID(), importedAt: earlier, periodStart: later, periodEnd: later,
            students: [student("B001", 7), student("B002", 6)]
        )
        let newReport = AttendanceReport(
            id: UUID(), importedAt: later, periodStart: earlier, periodEnd: earlier,
            students: [student(" b001 ", 9)]
        )
        let latest = EmployerAttendance.latestByStudent(in: [oldReport, newReport])
        try expect(latest["B001"]?.student.totalAttendance == 9, "Expected the latest import, not the latest period.")
        try expect(latest["B001"]?.report.id == newReport.id, "Expected the matching report's period to be retained.")
        try expect(latest["B002"]?.report.id == oldReport.id, "Expected the latest report containing each student.")
        try expect(latest["B003"] == nil, "Expected no attendance for an unmatched student.")
        let afterDeletion = EmployerAttendance.latestByStudent(in: [oldReport])
        try expect(afterDeletion["B001"]?.student.totalAttendance == 7, "Expected the previous report after deletion.")
        try expect(EmployerAttendance.latestByStudent(in: []).isEmpty, "Expected no attendance without reports.")
    }

    private static func importsEmployerWorkbookAndPersistsData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let workbook = """
        <workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>
        <sheet name="Other" sheetId="1" r:id="rId1"/><sheet name="Students" sheetId="2" r:id="rId2"/>
        </sheets></workbook>
        """
        let relationships = """
        <Relationships><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/></Relationships>
        """
        let sheet = """
        <worksheet><sheetData>
        <row><c r="A1" t="inlineStr"><is><t>Year</t></is></c><c r="B1" t="inlineStr"><is><t>Student ID</t></is></c><c r="C1" t="inlineStr"><is><t>Name</t></is></c><c r="D1" t="inlineStr"><is><t>Company</t></is></c><c r="E1" t="inlineStr"><is><t>Key Contact - Fname</t></is></c><c r="F1" t="inlineStr"><is><t>Sname</t></is></c><c r="G1" t="inlineStr"><is><t>Key Contact Email</t></is></c></row>
        <row><c r="A2" t="inlineStr"><is><t>Y1</t></is></c><c r="B2" t="inlineStr"><is><t>10001</t></is></c><c r="C2" t="inlineStr"><is><t>Example, Alex</t></is></c><c r="D2" t="inlineStr"><is><t>Acme</t></is></c><c r="E2" t="inlineStr"><is><t>Pat</t></is></c><c r="F2" t="inlineStr"><is><t>One</t></is></c><c r="G2" t="inlineStr"><is><t>one@example.com</t></is></c></row>
        <row><c r="A3" t="inlineStr"><is><t>Y2</t></is></c><c r="B3" t="inlineStr"><is><t>10002</t></is></c><c r="C3" t="inlineStr"><is><t>Example, Sam</t></is></c><c r="D3" t="inlineStr"><is><t>Acme</t></is></c><c r="E3" t="inlineStr"><is><t>Pat</t></is></c><c r="F3" t="inlineStr"><is><t>Two</t></is></c><c r="G3" t="inlineStr"><is><t>two@example.com</t></is></c></row>
        </sheetData></worksheet>
        """
        try Data(workbook.utf8).write(to: directory.appendingPathComponent("xl/workbook.xml"))
        try Data(relationships.utf8).write(to: directory.appendingPathComponent("xl/_rels/workbook.xml.rels"))
        try Data(sheet.utf8).write(to: directory.appendingPathComponent("xl/worksheets/sheet2.xml"))
        let archive = directory.appendingPathComponent("fixture.xlsx")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = directory
        zip.arguments = ["-q", "-r", archive.path, "xl"]
        try zip.run()
        zip.waitUntilExit()
        try expect(zip.terminationStatus == 0, "Expected the test workbook to be created.")
        let students = try XLSXImporter.parseEmployers(at: archive)
        try expect(students.count == 2, "Expected students from the named worksheet.")
        try expect(students[0].contactName == "Pat One" && students[1].contactName == "Pat Two",
                   "Expected different contacts for the same company to stay with their students.")
        let storage = directory.appendingPathComponent("data/employers.json")
        let directoryStore = try EmployerDirectory(fileURL: storage)
        try directoryStore.replace(with: students)
        let reopened = try EmployerDirectory(fileURL: storage)
        try expect(reopened.students == students, "Expected employer data to survive reopening.")
        let failedStore = try EmployerDirectory(fileURL: directory.appendingPathComponent("blocked/records.json"))
        try Data("file".utf8).write(to: directory.appendingPathComponent("blocked"))
        do {
            try failedStore.replace(with: students)
            throw TestFailure(description: "Expected a storage failure.")
        } catch is TestFailure {
            throw TestFailure(description: "Expected a storage failure.")
        } catch {
            try expect(failedStore.students.isEmpty, "A failed save must not update the in-memory list.")
        }
    }

    private static func rejectsInvalidEmployerRows() throws {
        let header = """
        <row><c r="A1" t="inlineStr"><is><t>Year</t></is></c><c r="B1" t="inlineStr"><is><t>Student ID</t></is></c><c r="C1" t="inlineStr"><is><t>Name</t></is></c><c r="D1" t="inlineStr"><is><t>Company</t></is></c><c r="E1" t="inlineStr"><is><t>Key Contact - Fname</t></is></c><c r="F1" t="inlineStr"><is><t>Sname</t></is></c><c r="G1" t="inlineStr"><is><t>Key Contact Email</t></is></c></row>
        """
        let row = """
        <row><c r="B2" t="inlineStr"><is><t>10001</t></is></c><c r="C2" t="inlineStr"><is><t>Example, Alex</t></is></c><c r="D2" t="inlineStr"><is><t>Acme</t></is></c></row>
        """
        do {
            _ = try XLSXImporter.parseEmployers(sharedStringsXML: nil, worksheetXML: Data("<worksheet><sheetData>\(header)\(row)\(row)</sheetData></worksheet>".utf8))
            throw TestFailure(description: "Expected duplicate student IDs to be rejected.")
        } catch is TestFailure {
            throw TestFailure(description: "Expected duplicate student IDs to be rejected.")
        } catch {}
    }

    private static func selectsReportsForAttendanceEmail() throws {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_759_276_800))
        let end = calendar.date(byAdding: .day, value: 6, to: start)!
        let laterEnd = calendar.date(byAdding: .day, value: 13, to: start)!
        let first = AttendanceReport(id: UUID(), importedAt: start, periodStart: start, periodEnd: end, students: [])
        let second = AttendanceReport(id: UUID(), importedAt: end, periodStart: start, periodEnd: end, students: [])
        let later = AttendanceReport(id: UUID(), importedAt: laterEnd, periodStart: end, periodEnd: laterEnd, students: [])
        let reports = [second, first, later]

        try expect(
            AttendanceReport.forEmail(reports, start: start, end: end, selectedReportID: second.id) == [second],
            "Expected the selected report only, even when another report has the same dates."
        )
        try expect(
            AttendanceReport.forEmail(reports, start: start, end: end, selectedReportID: nil) == [second, first],
            "Expected all fully enclosed reports when including the date range."
        )
        try expect(
            AttendanceReport.forEmail(reports, start: start, end: laterEnd, selectedReportID: nil) == reports,
            "Expected an expanded range to include later reports."
        )
        try expect(
            AttendanceReport.forEmail(reports, start: end, end: laterEnd, selectedReportID: second.id).isEmpty,
            "Expected the selected report to be excluded when its full period is outside the range."
        )
        try expect(
            AttendanceReport.forEmail(reports, start: end, end: start, selectedReportID: nil).isEmpty,
            "Expected an invalid date range to include no reports."
        )
    }

    private static func rendersAttendanceEmailTemplatePlaceholders() throws {
        let rendered = AttendanceEmailTemplate.render(
            "Hello {{forename}} ({{name}}), {{start_date}} to {{end_date}}:\n{{attendance_details}}",
            forename: "Alex",
            fullName: "Alex Example",
            startDate: "1 January 2026",
            endDate: "31 January 2026",
            attendanceDetails: "Attendance: 9 of 10"
        )
        try expect(
            rendered == "Hello Alex (Alex Example), 1 January 2026 to 31 January 2026:\nAttendance: 9 of 10",
            "Expected all supported email template placeholders to be replaced."
        )
    }

    private static func rendersEmailSubjectDatePlaceholders() throws {
        let rendered = AttendanceEmailTemplate.renderSubject(
            "Attendance update: {{start_date}} to {{end_date}}",
            startDate: "1 Jan 2026",
            endDate: "31 Jan 2026"
        )
        try expect(
            rendered == "Attendance update: 1 Jan 2026 to 31 Jan 2026",
            "Expected the custom email subject to render its date placeholders."
        )
    }

    private static func parsesRosterNameForEmailPersonalization() throws {
        let name = AttendanceEmailTemplate.name(fromRosterValue: "Smith, Mary Jane")
        try expect(name?.forename == "Mary Jane", "Expected the full forename after the comma.")
        try expect(name?.fullName == "Mary Jane Smith", "Expected the merge name in forename-surname order.")
        try expect(
            AttendanceEmailTemplate.name(fromRosterValue: "Incomplete") == nil,
            "Expected names without a comma to use the report-name fallback."
        )
    }

    private static func removesSingleLetterNameWords() throws {
        try expect(
            AttendanceEmailTemplate.displayName("Smith, Mary J.") == "Smith, Mary",
            "Expected one-letter initials to be removed from displayed roster names."
        )
        try expect(
            AttendanceEmailTemplate.displayName("Alex Example") == "Example, Alex",
            "Expected forename-surname names to be displayed as surname, forename."
        )
        let name = AttendanceEmailTemplate.name(fromRosterValue: "Smith, Mary J.")
        try expect(name?.forename == "Mary", "Expected one-letter initials to be removed from email forenames.")
        try expect(
            AttendanceEmailTemplate.displayName("J. Smith") == "Smith",
            "Expected one-letter initials to be removed from names without a roster comma."
        )
    }

    private static func parsesForenamesFromWorkbookColumns() throws {
        let sharedStrings = """
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <si><t>Student No</t></si>
          <si><t>Surname</t></si>
          <si><t>Forename</t></si>
          <si><t>10001</t></si>
          <si><t>Example</t></si>
          <si><t>Alex</t></si>
        </sst>
        """
        let worksheet = """
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1">
              <c r="A1" t="s"><v>0</v></c>
              <c r="B1" t="s"><v>1</v></c>
              <c r="C1" t="s"><v>2</v></c>
            </row>
            <row r="2">
              <c r="A2" t="s"><v>3</v></c>
              <c r="B2" t="s"><v>4</v></c>
              <c r="C2" t="s"><v>5</v></c>
            </row>
          </sheetData>
        </worksheet>
        """
        let names = try XLSXImporter.parseNames(
            sharedStringsXML: Data(sharedStrings.utf8),
            worksheetXML: Data(worksheet.utf8)
        )
        try expect(names["10001"]?.forename == "Alex", "Expected the workbook Forename field to be used.")
        try expect(names["10001"]?.displayName == "Example, Alex", "Expected workbook names in surname-forename order.")
        try expect(names["10001"]?.emailName == "Example, Alex", "Expected the email full name to use surname-forename order with a comma.")
    }

    private static func generatesSafeOutlookMailMergeScripts() throws {
        let message = OutlookEmailMessage(
            recipient: "alex@example.com",
            subject: "Attendance \"update\"",
            body: "Hello Alex,\nYour attendance is 90%."
        )
        let source = OutlookAppleScript.sendMessageSource(for: message)
        try expect(source.contains("tell application id \"com.microsoft.Outlook\""), "Expected the Outlook bundle identifier.")
        try expect(source.contains("make new to recipient"), "Expected an individual To recipient.")
        try expect(source.contains("Attendance \\\"update\\\""), "Expected quotes to be escaped in the subject.")
        try expect(source.contains("linefeed"), "Expected message newlines to be preserved.")
        try expect(source.contains("send outgoingMessage"), "Expected the generated script to send the message.")
        let draft = OutlookAppleScript.draftMessageSource(
            for: message, attachmentURL: URL(fileURLWithPath: "/tmp/example \"report\".pdf")
        )
        try expect(draft.contains("make new attachment at outgoingMessage"), "Expected the PDF to be attached.")
        try expect(draft.contains("example \\\"report\\\".pdf"), "Expected the attachment path to be escaped.")
        try expect(draft.contains("open outgoingMessage") && !draft.contains("save outgoingMessage"),
                   "Expected the draft to open without invoking Outlook's file-export save command.")
        try expect(!draft.contains("send outgoingMessage"), "Employer drafts must not be sent automatically.")
    }

    private static func parsesDemoAttendanceDataset() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "Examples/DemoAttendance.csv"))
        let report = try CSVImporter.parseReport(data: data)
        try expect(report.students.count == 20, "Expected the demo dataset to contain 20 students.")
        try expect(report.students.allSatisfy { $0.studentNumber.hasPrefix("DEMO") }, "Expected demo student IDs.")
        try expect(
            report.students.allSatisfy { $0.email?.isEmpty ?? true },
            "Expected the demo dataset to contain no email addresses."
        )
        try expect(
            report.students.filter { $0.attendancePercentage < 0.8 }.count == 8,
            "Expected the demo dataset to include a range of low-attendance students."
        )
    }

    private static func parsesAcademicReportMetadataAndTabSeparatedRows() throws {
        let tsv = """
        Report: Academic Report - Period: 21/09/2026  To 26/10/2026 - Generated: 28/10/2026 11:19:48
        Faculty: All - School: All - Course : BT_BSc Hons Computing Systems PT (8332) Y1 -  Module  : All
        Student No\tStudent Name\tPossible Attendance\tTotal Attendance\tAuthorised Absence\tUnauthorised Absence\t% Attended
        10001\tAlex Example\t20\t18\t1\t1\t90%
        """

        let imported = try CSVImporter.parseReport(data: Data(tsv.utf8))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "dd/MM/yyyy"

        try expect(imported.students.count == 1, "Expected the student header to be found after metadata rows.")
        try expect(imported.students[0].studentNumber == "10001", "Expected tab-separated student number.")
        try expect(imported.periodStart == formatter.date(from: "21/09/2026"), "Expected period start to be read from metadata.")
        try expect(imported.periodEnd == formatter.date(from: "26/10/2026"), "Expected period end to be read from metadata.")
    }

    private static func parsesQuotedNamesAndCalculatesAttendance() throws {
        let csv = """
        Report: Academic Report - Period: 21/09/2026 To 26/10/2026
        Student No,Student Name,Possible Attendance,Total Attendance,Authorised Absence,Unauthorised Absence,% Attended
        10001,"Alex, Example",20,18,1,1,90%
        """

        let students = try CSVImporter.parse(data: Data(("\u{feff}" + csv).utf8))
        try expect(students.count == 1, "Expected one student.")
        try expect(students[0].name == "Alex, Example", "Expected quoted name to be parsed.")
        try expect(abs(students[0].attendancePercentage - 0.9) < 0.0001, "Attendance should be computed from totals.")
        try expect(students[0].suppliedPercentage == 0.9, "Expected supplied percentage to be parsed.")
    }

    private static func parsesStudentRoster() throws {
        let csv = """
        Year,Student ID,Name,Programme,Email,Modules
        Y1,10001,"Example, Alex",Computing,alex@example.com,COM668
        Y2,10002,"Example, Sam",Computing,sam@example.com,"COM661, COM668"
        """

        let roster = try CSVImporter.parseRoster(data: Data(("\u{feff}" + csv).utf8))
        try expect(roster.count == 2, "Expected two roster entries.")
        try expect(roster["10001"]?.year == "Y1", "Expected student year to be parsed.")
        try expect(roster["10001"]?.name == "Example, Alex", "Expected the roster name to be parsed.")
        try expect(roster["10001"]?.email == "alex@example.com", "Expected student email to be parsed.")
        try expect(roster["10001"]?.isOnlyTaking(module: "COM668") == true, "Expected a student taking only COM668 to be identified.")
        try expect(roster["10002"]?.isOnlyTaking(module: "COM668") == false, "Expected students taking other modules to remain eligible.")
    }

    private static func decodesReportsSavedBeforeRosterFieldsExisted() throws {
        let json = """
        {
          "studentNumber": "10001",
          "name": "Alex Example",
          "possibleAttendance": 20,
          "totalAttendance": 18,
          "authorisedAbsence": 1,
          "unauthorisedAbsence": 1,
          "suppliedPercentage": 0.9
        }
        """
        let student = try JSONDecoder().decode(AttendanceStudent.self, from: Data(json.utf8))
        try expect(student.year == nil && student.email == nil, "Expected saved reports without roster fields to remain readable.")
    }

    private static func rejectsDuplicateRosterIDs() throws {
        let csv = """
        Year,Student ID,Email,Modules
        Y1,10001,alex@example.com,COM668
        Y2,10001,alex2@example.com,COM661
        """

        do {
            _ = try CSVImporter.parseRoster(data: Data(csv.utf8))
            throw TestFailure(description: "Duplicate roster IDs should be rejected.")
        } catch let error as AttendanceImportError {
            try expect(error.localizedDescription.contains("Student ID appears more than once"), "Expected duplicate roster ID validation.")
        }
    }

    private static func exportsOnlyStudentsBelowThreshold() throws {
        let students = try CSVImporter.parse(data: Data("""
        Report: Academic Report - Period: 21/09/2026 To 26/10/2026
        Student No,Student Name,Possible Attendance,Total Attendance
        10001,Alex Example,10,7
        10002,Sam Sample,10,6
        10003,Taylor Example,10,9
        """.utf8))
        let date = Date(timeIntervalSince1970: 1_759_276_800)
        let report = AttendanceReport(
            id: UUID(),
            importedAt: date,
            periodStart: date,
            periodEnd: date,
            students: students
        )
        let roster = try CSVImporter.parseRoster(data: Data("""
        Year,Student ID,Email,Modules
        Y1,10001,alex@example.com,COM668
        Y1,10002,sam@example.com,"COM661, COM668"
        Y1,10003,taylor@example.com,COM672
        """.utf8))
        let com668OnlyStudentNumbers = Set(roster.compactMap { studentNumber, entry in
            entry.isOnlyTaking(module: "COM668") ? studentNumber : nil
        })

        let exported = try CSVImporter.parse(
            data: CSVImporter.lowAttendanceCSVData(
                for: report,
                threshold: 0.8,
                excludingStudentNumbers: com668OnlyStudentNumbers
            )
        )
        try expect(exported.count == 1, "Expected export to include only students below the threshold.")
        try expect(exported[0].studentNumber == "10002", "Expected excluded students not to be exported.")
    }

    private static func excludesCOM668OnlyStudentsFromReports() throws {
        let students = try CSVImporter.parse(data: Data("""
        Report: Academic Report - Period: 21/09/2026 To 26/10/2026
        Student No,Student Name,Possible Attendance,Total Attendance
        10001,Alex Example,10,7
        10002,Sam Sample,10,8
        """.utf8))
        let date = Date(timeIntervalSince1970: 1_759_276_800)
        let report = AttendanceReport(
            id: UUID(),
            importedAt: date,
            periodStart: date,
            periodEnd: date,
            students: students
        )
        let roster = try CSVImporter.parseRoster(data: Data("""
        Year,Student ID,Email,Modules
        Y1,10001,alex@example.com,COM668
        Y1,10002,sam@example.com,"COM661, COM668"
        """.utf8))

        let filtered = report.excludingStudentsTakingOnly(module: "COM668", accordingTo: roster)
        try expect(filtered.students.count == 1, "Expected COM668-only students to be removed from the report.")
        try expect(filtered.students[0].studentNumber == "10002", "Expected students taking other modules to remain.")
    }

    private static func rejectsSpreadsheetWithoutReportPeriod() throws {
        let csv = """
        Student No,Student Name,Possible Attendance,Total Attendance
        10001,Alex Example,20,18
        """

        do {
            _ = try CSVImporter.parseReport(data: Data(csv.utf8))
            throw TestFailure(description: "A report without its spreadsheet period should be rejected.")
        } catch AttendanceImportError.invalidPeriodMetadata {
            return
        }
    }

    private static func rejectsDuplicateStudentNumbers() throws {
        let csv = """
        Report: Academic Report - Period: 21/09/2026 To 26/10/2026
        Student No,Student Name,Possible Attendance,Total Attendance
        10001,Alex Example,20,18
        10001,Sam Sample,20,17
        """

        do {
            _ = try CSVImporter.parse(data: Data(csv.utf8))
            throw TestFailure(description: "Duplicate student numbers should be rejected.")
        } catch let error as AttendanceImportError {
            try expect(error.localizedDescription.contains("appears more than once"), "Expected duplicate ID validation.")
        }
    }

    private static func rejectsAttendanceGreaterThanPossible() throws {
        let csv = """
        Report: Academic Report - Period: 21/09/2026 To 26/10/2026
        Student No,Student Name,Possible Attendance,Total Attendance
        10001,Alex Example,10,11
        """

        do {
            _ = try CSVImporter.parse(data: Data(csv.utf8))
            throw TestFailure(description: "Attendance greater than possible should be rejected.")
        } catch let error as AttendanceImportError {
            try expect(error.localizedDescription.contains("cannot exceed"), "Expected impossible totals validation.")
        }
    }

    private static func exportsAReportThatCanBeImportedAgain() throws {
        let students = try CSVImporter.parse(data: Data("""
        Report: Academic Report - Period: 21/09/2026 To 26/10/2026
        Student No,Student Name,Year,Email,Possible Attendance,Total Attendance
        10001,"Alex, Example",Y1,alex@example.com,20,18
        """.utf8))
        let start = Date(timeIntervalSince1970: 1_759_276_800)
        let report = AttendanceReport(
            id: UUID(),
            importedAt: start,
            periodStart: start,
            periodEnd: start,
            students: students
        )

        let exported = try CSVImporter.parse(data: CSVImporter.csvData(for: report))
        try expect(exported.count == 1, "Expected exported report to re-import.")
        try expect(exported[0].name == "Alex, Example", "Expected commas in names to round-trip.")
        try expect(exported[0].year == "Y1", "Expected student year to round-trip.")
        try expect(exported[0].email == "alex@example.com", "Expected student email to round-trip.")
        try expect(exported[0].attendancePercentage == 0.9, "Expected attendance totals to round-trip.")
        let reimportedReport = try CSVImporter.parseReport(data: CSVImporter.csvData(for: report))
        let expectedStart = Calendar.current.startOfDay(for: report.periodStart)
        try expect(reimportedReport.periodStart == expectedStart, "Expected report period to round-trip.")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        if !condition {
            throw TestFailure(description: message)
        }
    }
}

private struct TestFailure: LocalizedError {
    let description: String
    var errorDescription: String? { description }
}
