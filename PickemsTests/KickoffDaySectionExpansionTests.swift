import Foundation
import Testing
@testable import Pickems

struct KickoffDaySectionExpansionTests {
    private var eastern: Calendar { BowlPickListChrome.easternCalendar() }

    private func date(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        calendar: Calendar
    ) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.timeZone = calendar.timeZone
        return calendar.date(from: parts)!
    }

    @Test func defaultExpandedWhenTodayBeforeGameDay() {
        let cal = eastern
        let now = date(year: 2026, month: 12, day: 11, hour: 12, calendar: cal)
        let gameDay = date(year: 2026, month: 12, day: 12, hour: 15, calendar: cal)
        #expect(KickoffDaySectionExpansion.defaultIsExpanded(gameDay: gameDay, now: now, calendar: cal))
    }

    @Test func defaultExpandedWhenTodayEqualsGameDay() {
        let cal = eastern
        let gameDay = date(year: 2026, month: 12, day: 12, hour: 20, calendar: cal)
        let now = date(year: 2026, month: 12, day: 12, hour: 11, calendar: cal)
        #expect(KickoffDaySectionExpansion.defaultIsExpanded(gameDay: gameDay, now: now, calendar: cal))
    }

    @Test func defaultCollapsedWhenTodayAfterGameDay() {
        let cal = eastern
        let gameDay = date(year: 2026, month: 12, day: 12, hour: 15, calendar: cal)
        let now = date(year: 2026, month: 12, day: 13, hour: 9, calendar: cal)
        #expect(!KickoffDaySectionExpansion.defaultIsExpanded(gameDay: gameDay, now: now, calendar: cal))
    }

    @Test func collapseOverrideOnFutureDay() {
        let cal = eastern
        var state = KickoffDaySectionExpansion()
        let section = KickoffDaySectionExpansion.sectionKey(weekId: "2026-BOWL", dayKey: "2026-12-28")
        let gameDay = date(year: 2026, month: 12, day: 28, hour: 12, calendar: cal)
        let now = date(year: 2026, month: 12, day: 20, hour: 12, calendar: cal)
        #expect(state.isExpanded(sectionKey: section, gameDay: gameDay, now: now, calendar: cal))
        state.toggle(sectionKey: section, gameDay: gameDay, now: now, calendar: cal)
        #expect(!state.isExpanded(sectionKey: section, gameDay: gameDay, now: now, calendar: cal))
        state.toggle(sectionKey: section, gameDay: gameDay, now: now, calendar: cal)
        #expect(state.isExpanded(sectionKey: section, gameDay: gameDay, now: now, calendar: cal))
    }

    @Test func expandOverrideOnPastDay() {
        let cal = eastern
        var state = KickoffDaySectionExpansion()
        let section = KickoffDaySectionExpansion.sectionKey(weekId: "2026-BOWL", dayKey: "2026-12-20")
        let gameDay = date(year: 2026, month: 12, day: 20, hour: 12, calendar: cal)
        let now = date(year: 2026, month: 12, day: 28, hour: 12, calendar: cal)
        #expect(!state.isExpanded(sectionKey: section, gameDay: gameDay, now: now, calendar: cal))
        state.toggle(sectionKey: section, gameDay: gameDay, now: now, calendar: cal)
        #expect(state.isExpanded(sectionKey: section, gameDay: gameDay, now: now, calendar: cal))
    }

    @Test func midnightBoundaryOnGameDay() {
        let cal = eastern
        let gameDay = date(year: 2026, month: 12, day: 12, hour: 23, calendar: cal)
        let lateSameDay = date(year: 2026, month: 12, day: 12, hour: 23, calendar: cal)
            .addingTimeInterval(3_540)
        let earlyNextDay = date(year: 2026, month: 12, day: 13, hour: 0, calendar: cal)
            .addingTimeInterval(60)
        #expect(KickoffDaySectionExpansion.defaultIsExpanded(gameDay: gameDay, now: lateSameDay, calendar: cal))
        #expect(!KickoffDaySectionExpansion.defaultIsExpanded(gameDay: gameDay, now: earlyNextDay, calendar: cal))
    }

    @Test func setAllCollapsesEverySection() {
        let cal = eastern
        var state = KickoffDaySectionExpansion()
        let now = date(year: 2026, month: 12, day: 20, hour: 12, calendar: cal)
        let future = KickoffDaySectionExpansion.sectionKey(weekId: "2026-BOWL", dayKey: "2026-12-28")
        let past = KickoffDaySectionExpansion.sectionKey(weekId: "2026-BOWL", dayKey: "2026-12-18")
        let futureDay = date(year: 2026, month: 12, day: 28, hour: 12, calendar: cal)
        let pastDay = date(year: 2026, month: 12, day: 18, hour: 12, calendar: cal)
        state.setAll([future, past], expanded: false)
        #expect(!state.isExpanded(sectionKey: future, gameDay: futureDay, now: now, calendar: cal))
        #expect(!state.isExpanded(sectionKey: past, gameDay: pastDay, now: now, calendar: cal))
    }

    @Test func setAllExpandsEverySection() {
        let cal = eastern
        var state = KickoffDaySectionExpansion()
        let now = date(year: 2026, month: 12, day: 28, hour: 12, calendar: cal)
        let future = KickoffDaySectionExpansion.sectionKey(weekId: "2026-BOWL", dayKey: "2026-12-28")
        let past = KickoffDaySectionExpansion.sectionKey(weekId: "2026-BOWL", dayKey: "2026-12-20")
        let futureDay = date(year: 2026, month: 12, day: 28, hour: 12, calendar: cal)
        let pastDay = date(year: 2026, month: 12, day: 20, hour: 12, calendar: cal)
        state.setAll([future, past], expanded: true)
        #expect(state.isExpanded(sectionKey: future, gameDay: futureDay, now: now, calendar: cal))
        #expect(state.isExpanded(sectionKey: past, gameDay: pastDay, now: now, calendar: cal))
    }

    @Test func perDayToggleAfterSetAll() {
        let cal = eastern
        var state = KickoffDaySectionExpansion()
        let now = date(year: 2026, month: 12, day: 20, hour: 12, calendar: cal)
        let a = KickoffDaySectionExpansion.sectionKey(weekId: "2026-BOWL", dayKey: "2026-12-28")
        let b = KickoffDaySectionExpansion.sectionKey(weekId: "2026-BOWL", dayKey: "2026-12-29")
        let dayA = date(year: 2026, month: 12, day: 28, hour: 12, calendar: cal)
        let dayB = date(year: 2026, month: 12, day: 29, hour: 12, calendar: cal)
        state.setAll([a, b], expanded: true)
        state.toggle(sectionKey: a, gameDay: dayA, now: now, calendar: cal)
        #expect(!state.isExpanded(sectionKey: a, gameDay: dayA, now: now, calendar: cal))
        #expect(state.isExpanded(sectionKey: b, gameDay: dayB, now: now, calendar: cal))
    }

    @Test func sectionKeysScopedByWeek() {
        let cal = eastern
        var state = KickoffDaySectionExpansion()
        let dayKey = "2026-12-28"
        let gameDay = date(year: 2026, month: 12, day: 28, hour: 12, calendar: cal)
        let now = date(year: 2026, month: 12, day: 20, hour: 12, calendar: cal)
        let bowl = KickoffDaySectionExpansion.sectionKey(weekId: "2026-BOWL", dayKey: dayKey)
        let w15 = KickoffDaySectionExpansion.sectionKey(weekId: "2026-W15", dayKey: dayKey)
        state.toggle(sectionKey: bowl, gameDay: gameDay, now: now, calendar: cal)
        #expect(!state.isExpanded(sectionKey: bowl, gameDay: gameDay, now: now, calendar: cal))
        #expect(state.isExpanded(sectionKey: w15, gameDay: gameDay, now: now, calendar: cal))
    }
}