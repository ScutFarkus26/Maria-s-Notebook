// StudentMeetingsTab+InsightsSection.swift
// Meeting insights section with AI-powered analysis

import OSLog
import SwiftUI

extension StudentMeetingsTab {

    var meetingInsightsSection: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                // Header with timeframe picker
                HStack {
                    Label("Meeting Insights", systemImage: "sparkles")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Spacer()

                    Picker("Period", selection: $insightsTimeframeDays) {
                        Text("2 weeks").tag(14)
                        Text("1 month").tag(30)
                        Text("3 months").tag(90)
                        Text("6 months").tag(180)
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)

                    Button {
                        Task { await generateInsights() }
                    } label: {
                        Label(
                            meetingInsights == nil ? "Generate Review" : "Refresh",
                            systemImage: "sparkles"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isGeneratingInsights || meetingItems.isEmpty)
                }

                if isGeneratingInsights {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Analyzing meetings...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else if let insights = meetingInsights {
                    insightsContent(insights)
                } else if let error = insightsError {
                    insightsErrorView(error)
                } else {
                    Text("Generate a review when you want help noticing patterns across meetings.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - Insights Content

    @ViewBuilder
    func insightsContent(_ insights: MeetingInsightsResult) -> some View {
        // Sentiment + Summary
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: insights.sentiment.icon)
                    .foregroundStyle(sentimentColor(insights.sentiment))
                Text(insights.sentiment.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(sentimentColor(insights.sentiment))
            }

            Text(insights.progressSummary)
                .font(.subheadline)
                .foregroundStyle(.primary)
        }

        // Progress Trends
        if !insights.progressTrends.isEmpty {
            insightsList(
                title: "Progress",
                icon: "arrow.up.right",
                color: .green,
                items: insights.progressTrends
            )
        }

        // Regression Signals
        if !insights.regressionSignals.isEmpty {
            insightsList(
                title: "Needs Attention",
                icon: "exclamationmark.triangle",
                color: .orange,
                items: insights.regressionSignals
            )
        }

        // Neglected Areas
        if !insights.neglectedAreas.isEmpty {
            insightsList(
                title: "May Need Coverage",
                icon: "eye.slash",
                color: .blue,
                items: insights.neglectedAreas
            )
        }

        // Action Items
        if !insights.actionItems.isEmpty {
            insightsList(
                title: "Suggested Actions",
                icon: "checklist",
                color: .accentColor,
                items: insights.actionItems
            )
        }

        // Footer
        HStack {
            Text("\(insights.analyzedMeetingCount) meetings analyzed (\(insights.timeframeDescription))")
                .font(.caption2)
                .foregroundStyle(.tertiary)

            Spacer()

            Button {
                Task { await generateInsights() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.accent)
        }
    }

    // MARK: - Error View

    @ViewBuilder
    func insightsErrorView(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(error, systemImage: "exclamationmark.circle")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button {
                Task { await generateInsights() }
            } label: {
                Label("Try Again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - Helpers

    func insightsList(title: String, icon: String, color: Color, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)

            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 6) {
                    Circle()
                        .fill(color.opacity(0.5))
                        .frame(width: 5, height: 5)
                        .padding(.top, 5)

                    Text(item)
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
            }
        }
    }

    func sentimentColor(_ sentiment: MeetingSentiment) -> Color {
        switch sentiment {
        case .confident: .green
        case .progressing: .blue
        case .mixed: .orange
        case .struggling: .red
        case .insufficient: .secondary
        }
    }

    func generateInsights() async {
        guard !isGeneratingInsights else { return }

        isGeneratingInsights = true
        insightsError = nil

        guard student.id != nil else {
            insightsError = "Couldn't find this student. Close their page and open it again."
            isGeneratingInsights = false
            return
        }

        let cutoff = AppCalendar.shared.date(byAdding: .day, value: -insightsTimeframeDays, to: Date()) ?? Date()
        let relevantMeetings = meetingItems.filter { ($0.date ?? .distantPast) >= cutoff }

        guard !relevantMeetings.isEmpty else {
            insightsError = "No meetings in the last \(Self.periodPhrase(days: insightsTimeframeDays)). "
                + "Choose a longer time."
            isGeneratingInsights = false
            return
        }

        // The rows she owns, as before: the snapshot reads only rows that name her.
        let studentWorkModels = snapshot.ownedRows

        do {
            meetingInsights = try await dependencies.meetingInsightsService.analyzeMeetings(
                for: student,
                meetings: relevantMeetings,
                workModels: Array(studentWorkModels),
                lessonAssignments: lessonsSinceLastMeetingForStudent,
                timeframeDays: insightsTimeframeDays
            )
        } catch {
            Self.logger.warning("Meeting insights generation failed: \(error)")
            insightsError = AppErrorMessages.aiMessage(
                for: error,
                fallback: "Couldn't look over the meetings right now. Try again."
            )
        }

        isGeneratingInsights = false
    }

    /// The picker's period as it reads after "the last": "2 weeks", "month".
    static func periodPhrase(days: Int) -> String {
        switch days {
        case ...14: "2 weeks"
        case ...30: "month"
        case ...90: "3 months"
        case ...180: "6 months"
        default: "\(days) days"
        }
    }
}
