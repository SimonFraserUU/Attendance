import AppKit
import CoreText

enum EmployerAttendancePDF {
    static func make(group: EmployerContactGroup, report: AttendanceReport) throws -> Data {
        let contents = NSMutableAttributedString()
        let regular: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11)]
        let heading: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 16)]
        func append(_ text: String, attributes: [NSAttributedString.Key: Any]) {
            contents.append(NSAttributedString(string: text, attributes: attributes))
        }
        let period = "\(report.periodStart.formatted(date: .abbreviated, time: .omitted)) – \(report.periodEnd.formatted(date: .abbreviated, time: .omitted))"
        append("Student attendance\n", attributes: heading)
        append(
            "Company: \(group.company)\nContact: \(group.contactName)\nEmail: \(group.email)\nReport period: \(period)\n\n",
            attributes: regular
        )
        var attendance: [String: AttendanceStudent] = [:]
        for student in report.students {
            let key = EmployerAttendance.studentKey(student.studentNumber)
            guard attendance[key] == nil else {
                throw PDFError.duplicateStudentNumber(student.studentNumber)
            }
            attendance[key] = student
        }
        for student in group.students {
            let year = student.year.isEmpty ? "" : " (\(student.year))"
            append("\(student.name)\(year)\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 11)])
            if let record = attendance[EmployerAttendance.studentKey(student.studentNumber)] {
                let possible = record.possibleAttendance.formatted(.number.precision(.fractionLength(0...1)))
                let total = record.totalAttendance.formatted(.number.precision(.fractionLength(0...1)))
                let authorised = record.authorisedAbsence.formatted(.number.precision(.fractionLength(0...1)))
                let unauthorised = record.unauthorisedAbsence.formatted(.number.precision(.fractionLength(0...1)))
                let percentage = record.attendancePercentage.formatted(.percent.precision(.fractionLength(1)))
                append("Attendance: \(total) of \(possible) (\(percentage))\nAuthorised absence: \(authorised)   Unauthorised absence: \(unauthorised)\n\n", attributes: regular)
            } else {
                append("Attendance: Unavailable in this report\n\n", attributes: regular)
            }
        }

        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else {
            throw PDFError.creationFailed
        }
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let context = CGContext(consumer: consumer, mediaBox: &page, nil) else {
            throw PDFError.creationFailed
        }
        let framesetter = CTFramesetterCreateWithAttributedString(contents as CFAttributedString)
        let path = CGPath(rect: page.insetBy(dx: 42, dy: 42), transform: nil)
        var offset = 0
        while offset < contents.length {
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: offset, length: 0), path, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            guard visible.length > 0 else {
                throw PDFError.creationFailed
            }
            context.beginPDFPage(nil)
            CTFrameDraw(frame, context)
            context.endPDFPage()
            offset += visible.length
        }
        context.closePDF()
        return data as Data
    }

    private enum PDFError: LocalizedError {
        case creationFailed
        case duplicateStudentNumber(String)

        var errorDescription: String? {
            switch self {
            case .creationFailed: return "Could not generate the attendance PDF."
            case .duplicateStudentNumber(let number):
                return "The selected report contains more than one student with ID \(number)."
            }
        }
    }
}
