import Foundation

struct EmployerStudent: Codable, Equatable {
    let studentNumber: String
    let name: String
    let year: String
    let company: String
    let contactName: String
    let contactEmail: String
}

struct EmployerAttendance {
    let student: AttendanceStudent
    let report: AttendanceReport

    static func studentKey(_ number: String) -> String {
        number.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    static func latestByStudent(in reports: [AttendanceReport]) -> [String: EmployerAttendance] {
        var result: [String: EmployerAttendance] = [:]
        for report in reports {
            for student in report.students {
                let key = studentKey(student.studentNumber)
                if let existing = result[key], existing.report.importedAt >= report.importedAt {
                    continue
                }
                result[key] = EmployerAttendance(student: student, report: report)
            }
        }
        return result
    }
}

struct EmployerContactGroup: Equatable {
    let company: String
    let contactName: String
    let email: String
    var students: [EmployerStudent]

    var hasValidRecipient: Bool {
        guard contactName.split(whereSeparator: \.isWhitespace).first != nil else { return false }
        guard email.range(
            of: "^[A-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Z0-9](?:[A-Z0-9.-]*[A-Z0-9])?$",
            options: [.regularExpression, .caseInsensitive]
        ) != nil else { return false }
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].hasPrefix("."), !parts[0].hasSuffix("."),
              !parts[0].contains("..") else { return false }
        return parts[1].split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && !$0.hasPrefix("-") && !$0.hasSuffix("-")
        }
    }

    static func all(students: [EmployerStudent]) -> [EmployerContactGroup] {
        var companies: [String: String] = [:]
        for student in students {
            let company = student.company.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = company.lowercased()
            if companies[key] == nil { companies[key] = company }
        }
        return companies.values.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }.flatMap { forCompany($0, students: students) }
    }

    static func forCompany(_ company: String, students: [EmployerStudent]) -> [EmployerContactGroup] {
        struct ContactKey: Hashable {
            let name: String
            let email: String
        }
        let target = company.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var groups: [ContactKey: EmployerContactGroup] = [:]
        for student in students where student.company.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == target {
            let name = student.contactName.trimmingCharacters(in: .whitespacesAndNewlines)
            let email = student.contactEmail.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = ContactKey(name: name.lowercased(), email: email.lowercased())
            if groups[key] == nil {
                groups[key] = EmployerContactGroup(company: company, contactName: name, email: email, students: [])
            }
            groups[key]?.students.append(student)
        }
        return groups.values.sorted {
            let order = $0.contactName.localizedStandardCompare($1.contactName)
            return order == .orderedSame
                ? $0.email.localizedStandardCompare($1.email) == .orderedAscending
                : order == .orderedAscending
        }
    }
}

final class EmployerDirectory {
    private(set) var students: [EmployerStudent]
    private let fileURL: URL

    init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            students = try JSONDecoder().decode([EmployerStudent].self, from: Data(contentsOf: fileURL))
        } else {
            students = []
        }
    }

    func replace(with students: [EmployerStudent]) throws {
        let data = try JSONEncoder().encode(students)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
        self.students = students
    }
}
