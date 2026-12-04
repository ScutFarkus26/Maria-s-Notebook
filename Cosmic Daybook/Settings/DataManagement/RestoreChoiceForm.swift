import SwiftUI

/// The restore sheet's second step: the chosen backup, what restoring it
/// would change (`RestorePreview`, for the way chosen), and how it should
/// come back.
struct RestoreChoiceForm: View {
    @Bindable var viewModel: SettingsViewModel
    let preview: RestorePreview
    let backupDate: Date?
    let onRestore: () -> Void

    private var mode: BackupService.RestoreMode { viewModel.restoreMode }

    /// The kinds every backup holds that this one couldn't read: a Replace
    /// from it won't run (bug hunt 2026-11-02, #10), so it isn't offered.
    private var unreadableRequiredTypes: [String] {
        guard mode == .replace else { return [] }
        return BackupImporter.requiredTypesUnreadable(in: preview.warnings)
    }

    var body: some View {
        Form {
            backupSection
            modeSection
            if !preview.warnings.isEmpty {
                warningsSection
            }
            Section {
                restoreButton
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var restoreButton: some View {
        #if os(macOS)
        // Natural width, trailing, as the Mac's sheets put their action.
        HStack {
            Spacer()
            Button("Restore", action: onRestore)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!unreadableRequiredTypes.isEmpty)
        }
        #else
        Button(action: onRestore) {
            Text("Restore")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!unreadableRequiredTypes.isEmpty)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
        #endif
    }

    // MARK: - The backup

    private var backupSection: some View {
        Section {
            if let backupDate {
                LabeledContent("Backup from", value: RestoreDateText.title(backupDate))
                    .monospacedDigit()
            }
            countRow("Adds", preview.totalInserts)
            countRow("Goes back to the backup's version", totalUpdates)
            if preview.totalKept > 0 {
                countRow("Stays as it is", preview.totalKept)
            }
            countRow("Removes", preview.totalDeletes)
            if !kinds.isEmpty {
                DisclosureGroup("By kind") {
                    ForEach(kinds, id: \.self) { kind in
                        LabeledContent(kind, value: kindSummary(kind))
                            .monospacedDigit()
                    }
                }
            }
        } footer: {
            Text("What restoring this backup would change on this device.")
        }
    }

    private func countRow(_ label: String, _ count: Int) -> some View {
        LabeledContent(label) {
            Text(count, format: .number)
                .monospacedDigit()
        }
    }

    private var totalUpdates: Int { preview.entitySkips.values.reduce(0, +) }

    // The counts under their plain names ("Planned lessons", not "LessonAssignment").
    private var inserts: [String: Int] { BackupPlainNames.grouped(preview.entityInserts) }
    private var updates: [String: Int] { BackupPlainNames.grouped(preview.entitySkips) }
    private var keeps: [String: Int] { BackupPlainNames.grouped(preview.entityKept) }
    private var deletes: [String: Int] { BackupPlainNames.grouped(preview.entityDeletes) }

    /// The kinds with something to add, bring back, keep or remove.
    private var kinds: [String] {
        Set(inserts.keys).union(updates.keys).union(keeps.keys).union(deletes.keys)
            .filter { (inserts[$0] ?? 0) + (updates[$0] ?? 0) + (keeps[$0] ?? 0) + (deletes[$0] ?? 0) > 0 }
            .sorted()
    }

    /// "3 added · 2 back · 1 removed".
    private func kindSummary(_ kind: String) -> String {
        var parts: [String] = []
        if let count = inserts[kind], count > 0 { parts.append("\(count) added") }
        if let count = updates[kind], count > 0 { parts.append("\(count) back") }
        if let count = keeps[kind], count > 0 { parts.append("\(count) kept") }
        if let count = deletes[kind], count > 0 { parts.append("\(count) removed") }
        return parts.joined(separator: " · ")
    }

    // MARK: - How it comes back

    private var modeSection: some View {
        Section {
            modeRow(
                .merge,
                title: "Add what's missing",
                detail: "Brings back anything deleted since. Lessons, work and to-dos go back to the backup's version."
            )
            modeRow(
                .replace,
                title: "Replace my notebook",
                detail: "This device goes back to exactly how it was \(dateInSentence)."
            )
            if !unreadableRequiredTypes.isEmpty {
                let nouns = unreadableRequiredTypes.map { BackupPlainNames.noun(for: $0).lowercased() }
                Text(
                    "Part of this backup couldn't be read (\(nouns.joined(separator: ", "))), so it can't "
                        + "replace your notebook. Choose Add what's missing, or restore another backup."
                )
                .foregroundStyle(.secondary)
            }
        } header: {
            Text("How should it come back?")
        } footer: {
            Text(footer)
        }
    }

    private var dateInSentence: String {
        backupDate.map { RestoreDateText.inSentence($0) } ?? "when the backup was made"
    }

    /// Honest about what's kept: Replace makes a safety copy that puts the
    /// notebook back only if the restore stops partway, and deletes it once
    /// the restore works (`BackupTransactionManager.executeWithRollback`);
    /// Add what's missing makes none. Neither can be undone afterward.
    private var footer: String {
        let undo = "A restore can't be undone. To keep a copy of your notebook as it is now, back up first."
        return mode == .replace
            ? "If the restore stops partway, your notebook is put back as it was. " + undo
            : undo
    }

    private func modeRow(_ rowMode: BackupService.RestoreMode, title: String, detail: String) -> some View {
        Button {
            viewModel.chooseRestoreMode(rowMode)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                    Text(detail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if mode == rowMode {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == rowMode ? .isSelected : [])
    }

    // MARK: - Warnings

    private var warningsSection: some View {
        Section("Worth knowing") {
            ForEach(BackupWarningText.plain(preview.warnings), id: \.self) { warning in
                Text(warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TechnicalDetailsDisclosure(details: BackupWarningText.details(preview.warnings))
        }
    }
}
