//
//  CosmicDaybookApp+MainWindow.swift
//  Cosmic Daybook
//
//  The main window's root content: the loading and restoring placeholders,
//  onboarding, and the ready-state RootView with the app environment applied.
//

import OSLog
import SwiftUI

extension CosmicDaybookApp {
    // MARK: - Computed Properties

    var loadingMessage: String {
        switch bootstrapper.state {
        case .idle:
            return "Starting up…"
        case .initializingContainer:
            return "Opening your notebook…"
        case .migrating:
            return "Updating your notebook…"
        case .ready:
            return "Ready"
        }
    }

    // MARK: - App Flow Content

    @ViewBuilder
    var appFlowContent: some View {
        if bootstrapper.state == .ready {
            readyContent
        } else {
            VStack(spacing: 20) {
                ProgressView()
                    .controlSize(.large)
                Text(loadingMessage)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.clear)
        }
    }

    @ViewBuilder
    var readyContent: some View {
        if restoreCoordinator.isRestoring {
            VStack(spacing: 20) {
                ProgressView().controlSize(.large)
                Text("Restoring your backup…")
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.clear)
        } else if !hasCompletedOnboarding {
            OnboardingView()
        } else if let notebook = notebookOpener.notebook {
            RootView(classroomWorkspace: notebook.classroomWorkspace)
                .activeClassroomEnvironment(notebook.classroomWorkspace)
                .environment(\.calendar, AppCalendar.shared)
                .environment(\.appRouter, appRouter)
                .environment(notebook.saveCoordinator)
                .environment(restoreCoordinator)
                .environment(AlbumLibrary.shared)
                .gardenLook()
                .syncingFromICloudOverlay()
                .parentLockerPreviewOnLaunch(context: notebook.coreDataStack.viewContext)
        }
    }

    private static let logger = Logger.appMain

    var mainWindowContent: some View {
        Group {
            if databaseErrorCoordinator.error != nil || AppBootstrapping.initError != nil {
                DatabaseErrorView(errorCoordinator: databaseErrorCoordinator, appRouter: appRouter)
            } else {
                appFlowContent
            }
        }
        // Log state transitions, not evaluations: this body re-runs on every
        // change to the observed coordinators, and building a Logger plus two
        // log lines per evaluation sat on the hottest path in the app.
        .onChange(of: bootstrapper.state, initial: true) { _, state in
            Self.logger.info("App body: bootstrapper state: \(String(describing: state))")
        }
        // On the content every main window has from its first frame, not on
        // RootView: a Handoff that launches the app arrives while it still says
        // "Opening your notebook…", and the router holds the request until the
        // screen that answers it appears (bug hunt 2026-10-17 #32).
        .continuesHandoff(router: appRouter)
    }

    #if os(macOS)
    var settingsUnavailableMessage: String {
        if restoreCoordinator.isRestoring {
            return "Settings will be available when the restore finishes."
        }
        if !hasCompletedOnboarding {
            return "Finish setup in the main window to use Settings."
        }
        return loadingMessage
    }
    #endif
}
