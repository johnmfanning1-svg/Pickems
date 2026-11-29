import Foundation
import Testing

/// Keeps postseason headline playoff detection aligned with `firebase/functions/src/bowlWeek.ts`.
enum BowlPoolHeadlineParity {
    static func isPlayoffHeadline(_ headline: String?) -> Bool {
        guard let headline else { return false }
        return headline.localizedCaseInsensitiveContains("College Football Playoff")
    }

    static func playoffRound(_ headline: String?) -> String? {
        guard let headline else { return nil }
        let lower = headline.lowercased()
        if lower.contains("national championship") { return "championship" }
        if lower.contains("semifinal") { return "semifinal" }
        if lower.contains("quarterfinal") { return "quarterfinal" }
        if lower.contains("first round") { return "firstRound" }
        return nil
    }
}

struct BowlPoolHeadlineParityTests {
    @Test func week999NationalChampionshipHeadline() {
        let headline = "College Football Playoff National Championship Presented by AT&T"
        #expect(BowlPoolHeadlineParity.isPlayoffHeadline(headline))
        #expect(BowlPoolHeadlineParity.playoffRound(headline) == "championship")
    }

    @Test func nonPlayoffBowlHeadline() {
        let headline = "Boca Raton Bowl"
        #expect(!BowlPoolHeadlineParity.isPlayoffHeadline(headline))
        #expect(BowlPoolHeadlineParity.playoffRound(headline) == nil)
    }
}