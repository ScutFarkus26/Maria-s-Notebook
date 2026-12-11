// TodayViewDayCardsSection.swift
// Day-aware top cards: small banners that surfaced only when relevant, each
// with its own action and Hide until tomorrow (per date, under
// `UserDefaultsKeys.todayDayCardDismissedPrefix`). On the Mac they headed the
// right column; on iPhone and iPad they followed Gone quiet.
//
// There is no card now: the only one, Restock's, went with Restock
// (2026-12-10), and the card machinery left with it, because code that only
// runs for a card that can't exist drew "will never be executed" warnings.
// The section and its count stay so the layout keeps its place; a new card
// brings back its row, its dismissal and `dayCardsRefreshTrigger`.

import SwiftUI

extension TodayView {

    /// The cards Today can show; none since Restock left.
    enum DayCard: Hashable, CaseIterable {}

    /// Cards visible right now: none.
    var activeDayCards: [DayCard] { [] }

    /// Draws nothing while there is no card.
    var dayCardsListSection: some View { EmptyView() }
}
