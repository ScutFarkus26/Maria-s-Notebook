// WorksAgendaView+Actions.swift
// Calendar navigation and work item action methods for WorksAgendaView.

import SwiftUI
import CoreData
import OSLog
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
import PDFKit
#endif

extension WorksAgendaView {

    // MARK: - Actions

    func openDetail(_ w: CDWorkModel) {
        // Force save before opening
        saveCoordinator.save(viewContext, reason: "Save before opening work")

        guard let workID = w.id else { return }

        #if os(macOS)
        openWindow(id: "WorkDetailWindow", value: workID)
        #else
        selected = nil
        let token = SelectionToken(id: UUID(), workID: workID)
        Task {
            selected = token
        }
        #endif
    }

    /// Logs one status on the given rows in a single write, with Undo in the
    /// toast. The grid re-triages itself from the save notification.
    func logStatus(_ rows: [CDWorkModel], as status: WorkStatus) {
        do {
            let receipt = try WorkLogService.log(
                rows.map { WorkLogService.Entry(work: $0, status: status) },
                context: viewContext, saveCoordinator: saveCoordinator
            )
            let noun = receipt.rows == 1 ? "1 work item" : "\(receipt.rows) work items"
            dependencies.toastService.show("Logged \(noun) as \(status.displayName)", type: .success, duration: 5) {
                do {
                    try WorkLogService.undo(receipt.token, context: viewContext, saveCoordinator: saveCoordinator)
                } catch {
                    let message = PresentationFailureMessage.message(
                        for: error, fallback: "Couldn't undo that. Try again."
                    )
                    dependencies.toastService.show(message, type: .error, duration: 4)
                }
            }
        } catch {
            let message = PresentationFailureMessage.message(for: error, fallback: "Couldn't log that work. Try again.")
            dependencies.toastService.show(message, type: .error, duration: 4)
        }
    }

    /// Puts a work item on `day` to be checked: its earliest scheduled check-in
    /// moves there, or one is made (`WorkCheckInService.scheduleCheck`). The due
    /// date is the guide's and is left alone.
    ///
    /// `day` used to be today and nothing else — the button said so. It is a
    /// parameter now because the same write serves the Schedule menu and the
    /// calendar the selection bar opens.
    func schedule(_ w: CDWorkModel, on day: Date) {
        WorkCheckInService(context: viewContext).scheduleCheck(for: w, on: day)
        saveCoordinator.save(viewContext, reason: "Quick schedule work check")
    }

    #if os(macOS)
    func printWorkView() {
        let works = worksOnScreen()
        let items = makePrintItems(from: works)
        guard let pdfData = WorkPDFRenderer.renderPDF(
            items: items, sortMode: sortMode,
            searchText: debouncedSearchText
        ) else {
            dependencies.toastService.showError("Couldn't make the page to print. Try again.")
            return
        }

        let printInfo = WorkPDFRenderer.configuredPrintInfo()
        if let doc = PDFDocument(data: pdfData),
           let operation = doc.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: false) {
            operation.showsPrintPanel = true
            operation.showsProgressPanel = true
            operation.run()
        }
    }

    func exportWorkPDF() {
        let works = worksOnScreen()
        let items = makePrintItems(from: works)
        let currentSortMode = sortMode
        let currentSearchText = debouncedSearchText

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "Children Working.pdf"
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            guard let pdfData = WorkPDFRenderer.renderPDF(
                items: items,
                sortMode: currentSortMode,
                searchText: currentSearchText
            ) else {
                dependencies.toastService.showError("Couldn't make the PDF. Try again.")
                return
            }
            do {
                try pdfData.write(to: url, options: .atomic)
            } catch {
                Logger.work.error("Children Working PDF write failed: \(error, privacy: .public)")
                dependencies.toastService.showError(
                    "Couldn't save the PDF there. Choose another folder and try again."
                )
            }
        }
    }
    #endif

    // MARK: - Opening Records

    /// A caller asking for a particular record only has to get it into the
    /// workspace — the partition already knows which half holds it and which
    /// state it is in, so the requested scope is a fallback, not an instruction.
    /// This window's own request (the Go menu) comes first, else the router's.
    func consumeWorkspaceRequestIfNeeded() {
        // Lessons & Work was cut (2026-12-12): the Work page takes the
        // routes about work.
        guard pinnedKind == nil || pinnedKind == .work,
              let request = windowSectionRequests?.consumeLessonsAndWork()
            ?? appRouter.consumeLessonsAndWorkRequest()
        else { return }
        focusedPresentationID = request.presentationID
        focusedWorkID = request.workID

        let placement = placementFor(request)
        if let pinnedKind, placement.kind != pinnedKind { return }
        guard placement.bucket != .scheduled || placement.kind == .work else {
            // A scheduled presentation is already on screen in the pinned pane,
            // so open it and let the calendar reveal the record rather than
            // switching the half above it.
            isCalendarExpanded = true
            // History hides the calendar, so the half goes back to its list.
            setList(.open, for: workspaceKind)
            return
        }

        workspaceKindRaw = placement.kind.rawValue
        // A finished record is in that half's History; anything else is in
        // its live list, which a route always comes back to.
        setList(WorkspaceList.holding(placement.bucket), for: placement.kind)
        switch placement.kind {
        case .work:
            workChipRaw = WorkFilterChip.showing(placement.bucket).rawValue
        case .presentations:
            // An unresolved follow-up is the one presentation state that isn't
            // in the planning inbox, so it needs its own pill.
            break
        case .reports:
            // A route never lands on Reports: it names a lesson or work.
            break
        }
    }

    /// Where in the workspace a route's record actually is.
    ///
    /// The partition is asked first, because the record's real state beats
    /// whatever the caller guessed. `preferredKind` decides only for routes
    /// that name no record at all.
    func placementFor(
        _ request: AppRouter.LessonsAndWorkRequest
    ) -> (kind: WorkspaceKind, bucket: TriageBucket) {
        if let workID = request.workID,
           let bucket = TriageBucket.workspaceCases.first(where: { bucket in
               partition.work[bucket].contains { $0.id == workID }
           }) {
            return (.work, bucket)
        }
        if let presentationID = request.presentationID,
           let bucket = TriageBucket.workspaceCases.first(where: { bucket in
               partition.presentations[bucket].contains { $0.id == presentationID }
           }) {
            return (.presentations, bucket)
        }
        let kind = request.preferredKind
            ?? WorkspaceKind.holding(
                presentationID: request.presentationID,
                workID: request.workID
            )
        return (kind, request.scope)
    }

    func openPresentation(_ assignment: CDLessonAssignment) {
        #if os(macOS)
        guard let id = assignment.id else { return }
        openWindow(id: "PresentationDetailWindow", value: id)
        #else
        selectedLessonAssignment = assignment
        #endif
    }

    func openWork(id: UUID) {
        guard let work = fetchWork(id: id) else { return }
        openDetail(work)
    }

    @ViewBuilder
    func sheetContent(for token: SelectionToken) -> some View {
        let work = fetchWork(id: token.workID)
        if let w = work {
            WorkDetailView(workID: w.id ?? UUID())
                .id(token.id)
        } else {
            ContentUnavailableView("Work not found", systemImage: "exclamationmark.triangle")
        }
    }

    func fetchWork(id: UUID) -> CDWorkModel? {
        viewContext.object(CDWorkModel.self, id: id)
    }
}
