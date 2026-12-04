import CoreData
import SwiftUI

/// Settings › Sync and backup › Library check: the same checks as the
/// `data_checks` tool's library check (`LibraryChecks`), run when asked. It
/// looks and lists; it never changes a lesson.
struct LibraryCheckCard: View {
    @Environment(\.dependencies) private var dependencies
    @Environment(\.notebookDependencies) private var notebookDependencies
    @State private var report: LibraryChecks.Report?
    @State private var isChecking = false

    private var notebook: AppDependencies { notebookDependencies ?? dependencies }

    var body: some View {
        SettingsGroup(
            .libraryCheck,
            footer: "Only looks. Nothing in your lessons changes; fix a name or an order yourself, or ask Claude."
        ) {
            LibraryCheckResults(report: report, isChecking: isChecking, onCheck: check)
        }
    }

    private func check() {
        isChecking = true
        report = LibraryChecks.report(in: notebook.coreDataStack.viewContext)
        isChecking = false
    }
}

/// The button, and a row per check once it has run.
struct LibraryCheckResults: View {
    let report: LibraryChecks.Report?
    var isChecking = false
    var onCheck: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
            Button(action: onCheck) {
                Label(report == nil ? "Check the library" : "Check again", systemImage: "checklist")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isChecking)

            if let report {
                Text(report.total == 0 ? "Nothing to look at." : "\(report.total) to look at.")
                    .font(.callout.weight(.medium))
                ForEach(report.sections) { section in
                    row(section)
                    if section.id != report.sections.last?.id { Divider() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ section: LibraryChecks.Section) -> some View {
        if section.findings.isEmpty {
            HStack {
                Label(section.title, systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                Spacer()
                Text("None").foregroundStyle(.secondary)
            }
            .font(.callout)
            .accessibilityElement(children: .combine)
        } else {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
                    let shown = Array(section.findings.prefix(Self.shownFindings).enumerated())
                    ForEach(shown, id: \.offset) { _, finding in
                        findingView(finding)
                    }
                    if section.count > Self.shownFindings {
                        Text("and \(section.count - Self.shownFindings) more. Ask Claude for the full list.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, AppTheme.Spacing.xsmall)
            } label: {
                HStack {
                    Label(section.title, systemImage: "exclamationmark.circle")
                    Spacer()
                    Text("\(section.count)").monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
    }

    private static let shownFindings = 40

    private func findingView(_ finding: LibraryChecks.Finding) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(finding.summary).font(.caption.weight(.semibold))
            ForEach(Array(finding.lines.enumerated()), id: \.offset) { _, line in
                Text(line.text).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
