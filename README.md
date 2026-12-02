# Attendance Tracker

A native macOS app for reviewing student attendance summary CSVs. Imported report history and the student roster are stored locally on this Mac.

## Run

Requires macOS 14 or newer and the Swift command-line tools.

From this directory, build and launch the native Mac app:

```sh
./run.sh
```

The app accepts comma-separated CSV and tab-separated exports. It finds the student header row even when report metadata appears above it. The report metadata must include a period in `dd/MM/yyyy To dd/MM/yyyy` form; the app reads the dates from that row and rejects files without a readable period.

The required student columns (header spelling is case-insensitive) are:

- `Student No`
- `Student Name`
- `Possible Attendance`
- `Total Attendance`

These columns are optional:

- `Authorised Absence` (optional)
- `Unauthorised Absence` (optional)
- `% Attended` (optional; displayed attendance is calculated from Total ÷ Possible)
- `Year` and `Email` (optional; otherwise matched from the bundled roster)

For testing, you can manually import the [demo CSV](Examples/DemoAttendance.csv). It contains fictional students with `DEMO` IDs and no email addresses.

Each import is saved as a separate report. Students whose roster lists only COM668 are excluded from report views, summaries, and exports. Use **Export Low-Attendance CSV** to export the remaining students below the selected threshold. The export includes the report date range. If no students meet both criteria, the app displays a message instead of creating an empty file. Imported reports are stored under `~/Library/Application Support/AttendanceTracker/`.

Place `StudentRoster.csv` at `~/Library/Application Support/AttendanceTracker/StudentRoster.csv`. The app reads it automatically at launch; it is not bundled with the app or needed in the GitHub repository. The roster supplies Year and Email, matched by `Student ID` and `Student No`, and its Modules column is used to exclude students taking only COM668. Keep this file local because it contains personal data.

Place `Names.xlsx` at `~/Library/Application Support/AttendanceTracker/Names.xlsx`, alongside `StudentRoster.csv`. Its first worksheet must include `Student No`, `Surname`, and `Forename` columns. The app matches names by student number and uses the workbook's `Surname` and `Forename` fields for student lists and email drafts. Standalone one-letter words are omitted. If a student number is not present in the workbook, the app falls back to the roster's Name field and then the report name. The workbook is read locally and is not copied into the repository.

Open **Employers** and choose **Import Workbook** to import an `.xlsx` file with a `Students` worksheet. It must include `Year`, `Student ID`, `Name`, `Company`, `Key Contact - Fname`, `Sname`, and `Key Contact Email` columns. The form lists companies and their distinct contacts without showing student details. Each student's contact assignment is retained for preparing reports. The imported list is saved locally in `~/Library/Application Support/AttendanceTracker/employers.json` and remains available after closing the app or deleting reports. Importing another workbook replaces the list after confirmation; edit the workbook and reimport to update it. Keep this file local because it contains personal data.

To prepare an employer email, select a contact in **Employers** and click **Prepare Email**. To prepare all contacts, click **Email All Employers**. Choose one imported attendance report and review the contact-specific PDF previews before creating Outlook drafts. Each greeting uses the first word of the contact name. Each draft contains only students assigned to that contact, including students absent from the selected report marked unavailable. The PDF includes the report period, attendance and absences and may include COM668-only students. If any contact has missing or invalid details, the all-employers action lists the problems and creates no drafts; correct the workbook and reimport it. A warning appears when different contact names share an email address: verify the address before proceeding. Microsoft Outlook and macOS Automation permission are required. The app creates and opens separate drafts but never sends them; review each recipient and attachment in Outlook before sending. If creation stops partway through, check Outlook for completed or partial drafts before retrying. A temporary PDF is removed after Outlook accepts the attachment; if cleanup fails, the app reports its location for manual removal.

The sidebar slider sets the low-attendance threshold used by the report summary and CSV export. Attendance Tracker sends no notifications; importing reports and creating email drafts remain manual actions.

Use **Email Attendance** to select a date range and one or more students with valid email addresses. It defaults to the currently selected report and its dates. Check **Include all reports within the date range** to include other reports, including reports covering the same dates. Only complete report periods within the selected range are included; each report's attendance values are shown separately. Use the **Mail Merge** section to edit the email subject and shared message. Click **Save** to keep both locally for future emails without submitting; submitting also saves them. Both fields must be nonempty. The default subject includes `{{start_date}}` and `{{end_date}}`, which insert the selected date range. Message placeholders `{{forename}}` and `{{name}}` use the workbook's `Forename` and `Surname` fields; `{{name}}` is rendered as `Surname, Forename`. If no workbook match exists, the roster name and then report name are used. `{{start_date}}`, `{{end_date}}`, and `{{attendance_details}}` insert the date range and selected attendance reports into the message. With automatic sending unchecked, submitting opens individual prefilled drafts in the configured macOS email app. Checking **Send automatically with Microsoft Outlook** sends one individual email per selected student after a final recipient-count confirmation; macOS may ask permission for Attendance Tracker to control Outlook. Emails are never sent to other students as CC or BCC recipients.

Double-click anywhere on a student's row to open a prefilled attendance email for the currently selected report.

Click any student table column heading to sort by that field; click it again to reverse the sort order.

## Test

```sh
make test
```
