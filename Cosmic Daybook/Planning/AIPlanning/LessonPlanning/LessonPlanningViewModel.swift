import Foundation
import CoreData
import OSLog

/// ViewModel for the AI lesson planning assistant UI.
/// Manages planning session state, message history, recommendation actions,
/// and bridges between the view layer and LessonPlanningService.
@Observable
final class LessonPlanningViewModel {
    private static let logger = Logger.ai

    // MARK: - State

    var messages: [PlanningMessage] = []
    var recommendations: [LessonRecommendation] = []
    var isLoading = false
    var currentStep: PipelineStep = .idle
    var selectedDepth: PlanningDepth = .standard
    var errorMessage: String?

    let mode: PlanningMode

    private(set) var currentSession: PlanningSession?
    @ObservationIgnored private var planningService: LessonPlanningService?
    @ObservationIgnored private var managedObjectContext: NSManagedObjectContext?
    @ObservationIgnored private var saveCoordinator: SaveCoordinator?
    /// The model call under way, cancelled when the assistant closes so a
    /// reply nobody will read doesn't keep the on-device model running.
    @ObservationIgnored private var modelTask: Task<Void, Never>?
    /// Recommendations already put into the plan, so Apply can't add them twice.
    private(set) var appliedRecommendationIDs: Set<UUID> = []

    // MARK: - Computed

    var modeTitle: String {
        switch mode {
        case .singleStudent: return "Student Plan"
        }
    }

    /// Apply shows only while an accepted recommendation is still to go in.
    var canApplyPlan: Bool {
        !recommendationsToApply.isEmpty
    }

    var acceptedRecommendations: [LessonRecommendation] {
        recommendations.filter { $0.decision == .accepted }
    }

    /// Accepted and not yet in the plan: what Apply adds.
    var recommendationsToApply: [LessonRecommendation] {
        acceptedRecommendations.filter { !appliedRecommendationIDs.contains($0.id) }
    }
    
    // MARK: - Init
    
    init(mode: PlanningMode) {
        self.mode = mode
        
        // Read saved default depth, fallback to standard
        let savedDepth = UserDefaults.standard.string(forKey: UserDefaultsKeys.lessonPlanningDefaultDepth)
            .flatMap { PlanningDepth(rawValue: $0) }
        selectedDepth = savedDepth?.effective ?? .standard
    }
    
    /// Configure with dependencies (called from view's onAppear)
    func configure(context: NSManagedObjectContext, mcpClient: MCPClientProtocol, saveCoordinator: SaveCoordinator) {
        self.managedObjectContext = context
        self.saveCoordinator = saveCoordinator
        self.planningService = LessonPlanningService(context: context, mcpClient: mcpClient)
    }

    // MARK: - Actions

    /// Stops the model call under way. Called when the assistant closes:
    /// nothing is saved until Apply, so an unfinished reply has nowhere to go.
    func cancelPendingWork() {
        modelTask?.cancel()
        modelTask = nil
    }
    
    /// Starts the planning pipeline.
    func startPlanning() {
        guard let service = planningService, let context = managedObjectContext else {
            errorMessage = "Lesson planning isn't ready yet. Close this and try again."
            return
        }
        
        isLoading = true
        errorMessage = nil
        currentStep = .gatheringData
        
        modelTask = Task {
            do {
                switch mode {
                case .singleStudent(let studentID):
                    try await planForStudent(studentID, service: service, context: context)
                }
            } catch {
                Self.logger.warning("Planning failed: \(error)")
                // Shown once, in the error banner.
                errorMessage = AppErrorMessages.aiMessage(
                    for: error, fallback: "Couldn't make a plan. Try again in a moment."
                )
                currentStep = .idle
            }
            isLoading = false
        }
    }
    
    /// Sends a follow-up message in the conversation. Ignored while a reply
    /// is on its way (a "Why?" tap stays enabled then, though the text field
    /// doesn't): each call copies the session, so two at once left whichever
    /// reply came last to write over the other's question and answer.
    func sendMessage(_ text: String) {
        guard !isLoading,
              !text.trimmed().isEmpty,
              var session = currentSession,
              let service = planningService else { return }
        
        let trimmed = text.trimmed()
        messages.append(PlanningMessage(role: .teacher, content: trimmed))
        
        isLoading = true
        currentStep = .respondingToQuestion
        
        modelTask = Task {
            do {
                let newRecs = try await service.respondToQuestion(trimmed, inSession: &session)
                self.currentSession = session
                
                if !newRecs.isEmpty {
                    self.recommendations = newRecs
                }
                
                // Sync messages from session
                self.messages = session.messages
                currentStep = .presentingPlan
            } catch {
                Self.logger.warning("Follow-up failed: \(error)")
                messages.append(PlanningMessage(
                    role: .system,
                    content: AppErrorMessages.aiMessage(
                        for: error, fallback: "Couldn't answer that. Try again in a moment."
                    )
                ))
                currentStep = .awaitingInput
            }
            isLoading = false
        }
    }
    
    /// Accepts a recommendation.
    func acceptRecommendation(_ id: UUID) {
        guard let index = recommendations.firstIndex(where: { $0.id == id }) else { return }
        recommendations[index].decision = .accepted

        if let session = currentSession, let context = managedObjectContext {
            PlanningFeedbackTracker.recordDecision(
                recommendation: recommendations[index],
                decision: .accepted,
                session: session,
                context: context
            )
            saveFeedback(in: context)
        }
    }

    /// Rejects a recommendation.
    func rejectRecommendation(_ id: UUID) {
        guard let index = recommendations.firstIndex(where: { $0.id == id }) else { return }
        recommendations[index].decision = .rejected

        if let session = currentSession, let context = managedObjectContext {
            PlanningFeedbackTracker.recordDecision(
                recommendation: recommendations[index],
                decision: .rejected,
                session: session,
                context: context
            )
            saveFeedback(in: context)
        }
    }

    /// The decision record is only a calibration hint, so a failed save is
    /// logged (by the coordinator) rather than shown.
    private func saveFeedback(in context: NSManagedObjectContext) {
        saveCoordinator?.save(context, reason: "Planning feedback", alertOnFailure: false)
    }
    
    /// Applies the accepted recommendations not yet in the plan by creating
    /// CDLessonAssignment drafts, and saves them. A failed save takes the new
    /// drafts back out, so trying again can't leave two of each.
    func applyPlan() {
        guard !isLoading,
              let service = planningService,
              let context = managedObjectContext,
              let saveCoordinator else { return }

        let toApply = recommendationsToApply
        guard !toApply.isEmpty else { return }

        isLoading = true
        currentStep = .creatingAssignments
        defer { isLoading = false }

        let insertedBefore = context.insertedObjects
        do {
            let created = try service.applyRecommendations(toApply)
            guard saveCoordinator.save(context, reason: "Apply AI lesson plan", alertOnFailure: false) else {
                throw PlanningError.saveFailed
            }
            appliedRecommendationIDs.formUnion(toApply.map(\.id))

            messages.append(PlanningMessage(
                role: .assistant,
                content: "Added \(created.count) \(created.count == 1 ? "lesson" : "lessons") to the plan."
            ))

            currentStep = .complete
        } catch {
            Self.logger.warning("Failed to apply plan: \(error)")
            for object in context.insertedObjects.subtracting(insertedBefore) {
                context.delete(object)
            }
            // Not an Apple Intelligence failure: the lessons didn't go into the plan.
            errorMessage = "Couldn't add these lessons to your plan. Nothing was added. Try again."
            currentStep = .presentingPlan
        }
    }
    
    // MARK: - Private Pipeline Methods
    
    private func planForStudent(
        _ studentID: UUID,
        service: LessonPlanningService,
        context: NSManagedObjectContext
    ) async throws {
        let students = fetchStudents(context: context)
        guard let student = students.first(where: { $0.id == studentID }) else {
            throw PlanningError.studentNotFound
        }
        
        currentStep = .gatheringEvidence
        messages.append(PlanningMessage(
            role: .system,
            content: "Looking over \(student.firstName)'s lessons and notes…"
        ))
        
        currentStep = .generatingPlan
        
        let (recs, session) = try await service.suggestNextLessons(
            for: student,
            depth: selectedDepth
        )
        
        self.currentSession = session
        self.recommendations = recs
        self.messages = session.messages
        self.currentStep = .presentingPlan
    }
    
    /// The visible roster by last name only (no first-name tiebreak).
    private func fetchStudents(context: NSManagedObjectContext) -> [CDStudent] {
        DataQueryService(context: context).fetchAllStudents(
            excludeTest: true, excludeWithdrawn: true,
            sortBy: [NSSortDescriptor(keyPath: \CDStudent.lastName, ascending: true)]
        )
    }
}

// MARK: - Planning Errors

enum PlanningError: Error, LocalizedError {
    case studentNotFound
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .studentNotFound: return "Couldn't find this student. Close this and open it again."
        case .saveFailed: return "Couldn't add these lessons to your plan. Nothing was added. Try again."
        }
    }
}
