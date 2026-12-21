import Foundation
import FirebaseFirestore

/// Pure helpers so a missing or mismatched Firestore `id` cannot drop a game
/// from `compactMap { try? $0.data(as:) }`.
enum SlateGameDecoding {
    /// Prefers the stored `id` field (pick maps use it), then the document id,
    /// then `espnEventId`.
    static func resolvedId(fieldId: String?, documentId: String?, espnEventId: String?) -> String? {
        let candidates = [fieldId, documentId, espnEventId]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return candidates.first
    }

    static func stringValue(_ value: Any?) -> String? {
        switch value {
        case let s as String:
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.stringValue
        case let i as Int:
            return String(i)
        case let i as Int64:
            return String(i)
        default:
            return nil
        }
    }

    static func optionalDouble(_ value: Any?) -> Double? {
        if value == nil || value is NSNull { return nil }
        switch value {
        case let d as Double: return abs(d)
        case let n as NSNumber: return abs(n.doubleValue)
        case let s as String:
            guard let parsed = Double(s) else { return nil }
            return abs(parsed)
        default: return nil
        }
    }

    static func doubleValue(_ value: Any?) -> Double {
        switch value {
        case let d as Double: return abs(d)
        case let n as NSNumber: return abs(n.doubleValue)
        case let s as String: return abs(Double(s) ?? 0)
        default: return 0
        }
    }

    static func intValue(_ value: Any?) -> Int? {
        switch value {
        case let i as Int: return i
        case let n as NSNumber: return n.intValue
        case let s as String: return Int(s)
        default: return nil
        }
    }

    static func boolValue(_ value: Any?) -> Bool {
        switch value {
        case let b as Bool: return b
        case let n as NSNumber: return n.boolValue
        case let s as String:
            return s == "true" || s == "1"
        default: return false
        }
    }

    /// Games first (real slate docs), then nominations that are not already on the slate.
    static func mergedSlate(games: [SlateGame], nominations: [Nomination]) -> [SlateGame] {
        var seen = Set<String>()
        var result: [SlateGame] = []
        for game in games {
            let key = game.espnEventId.isEmpty ? game.id : game.espnEventId
            if seen.insert(key).inserted {
                result.append(game)
            }
        }
        for nom in nominations {
            if seen.insert(nom.espnEventId).inserted {
                result.append(nom.asSlateGame())
            }
        }
        return sortedByKickoff(result)
    }

    static func sortedByKickoff(_ games: [SlateGame]) -> [SlateGame] {
        games.sorted { lhs, rhs in
            if lhs.kickoff != rhs.kickoff { return lhs.kickoff < rhs.kickoff }
            return lhs.id < rhs.id
        }
    }

    static func make(documentId: String, data: [String: Any], kickoff: Date) -> SlateGame? {
        let fieldId = stringValue(data["id"])
        let espn = stringValue(data["espnEventId"])
        guard let id = resolvedId(fieldId: fieldId, documentId: documentId, espnEventId: espn) else {
            return nil
        }
        let espnEventId = espn ?? id
        let homeName = stringValue(data["homeTeamName"]) ?? "Home"
        let awayName = stringValue(data["awayTeamName"]) ?? "Away"
        let statusRaw = stringValue(data["status"]) ?? SlateGame.GameStatus.scheduled.rawValue
        return SlateGame(
            id: id,
            espnEventId: espnEventId,
            homeTeamId: stringValue(data["homeTeamId"]) ?? "home",
            homeTeamName: homeName,
            homeTeamAbbreviation: stringValue(data["homeTeamAbbreviation"])
                ?? String(homeName.prefix(4)).uppercased(),
            homeTeamLogoURL: stringValue(data["homeTeamLogoURL"]),
            awayTeamId: stringValue(data["awayTeamId"]) ?? "away",
            awayTeamName: awayName,
            awayTeamAbbreviation: stringValue(data["awayTeamAbbreviation"])
                ?? String(awayName.prefix(4)).uppercased(),
            awayTeamLogoURL: stringValue(data["awayTeamLogoURL"]),
            spread: doubleValue(data["spread"]),
            spreadTeamId: stringValue(data["spreadTeamId"])
                ?? stringValue(data["homeTeamId"])
                ?? "home",
            lockedSpread: optionalDouble(data["lockedSpread"]),
            lockedSpreadTeamId: stringValue(data["lockedSpreadTeamId"]),
            liveSpread: optionalDouble(data["liveSpread"]),
            liveSpreadTeamId: stringValue(data["liveSpreadTeamId"]),
            kickoff: kickoff,
            status: SlateGame.GameStatus(rawValue: statusRaw) ?? .scheduled,
            homeScore: intValue(data["homeScore"]),
            awayScore: intValue(data["awayScore"]),
            winnerTeamId: stringValue(data["winnerTeamId"]),
            broadcastLabel: stringValue(data["broadcastLabel"]),
            isNeutralSite: boolValue(data["isNeutralSite"]),
            teamsPending: data["teamsPending"] == nil
                ? nil
                : boolValue(data["teamsPending"]),
            isPlayoff: data["isPlayoff"] == nil ? nil : boolValue(data["isPlayoff"]),
            playoffRound: stringValue(data["playoffRound"]),
            eventNote: stringValue(data["eventNote"])
        )
    }

    /// Keep in sync with `catalogLeagueSpreadUnset` in `bowlCatalogSync.ts`.
    /// Uses the stored Firestore `spreadTeamId` value (missing / empty / placeholder), not decode fallbacks.
    /// `spread: 0` with a real stored `spreadTeamId` is a commissioner pick'em — not unset.
    static func leagueSpreadUnset(storedSpreadTeamId: Any?, spread: Double) -> Bool {
        if storedSpreadTeamId == nil || storedSpreadTeamId is NSNull {
            return true
        }
        let raw = stringValue(storedSpreadTeamId) ?? ""
        if ShortSlateCap.isPlaceholderTeamId(raw) {
            return true
        }
        if !spread.isFinite {
            return true
        }
        return false
    }

    /// Fill the league line from ESPN only while the stored line is still unset.
    /// Never overwrite commissioner lines or pick'em zeros. Locked / non-scheduled games are skipped.
    static func spreadRepair(
        existing: SlateGame,
        espn: SlateGame,
        spreadLocked: Bool = false,
        storedSpreadTeamId: Any?
    ) -> (spread: Double, spreadTeamId: String)? {
        guard !spreadLocked else { return nil }
        guard existing.status == .scheduled else { return nil }
        guard leagueSpreadUnset(storedSpreadTeamId: storedSpreadTeamId, spread: existing.spread) else { return nil }
        guard espnCatalogFillLine(from: espn) != nil else { return nil }
        if existing.spread == espn.spread && existing.spreadTeamId == espn.spreadTeamId {
            return nil
        }
        return (abs(espn.spread), espn.spreadTeamId)
    }

    /// Mirror `espnCatalogLineFromPayload` — catalog must not impose pick'em `0` from ESPN.
    private static func espnCatalogFillLine(from espn: SlateGame) -> (spread: Double, spreadTeamId: String)? {
        if espn.teamsPending == true { return nil }
        if ShortSlateCap.teamsPendingFromSides(
            homeTeamId: espn.homeTeamId,
            homeTeamName: espn.homeTeamName,
            awayTeamId: espn.awayTeamId,
            awayTeamName: espn.awayTeamName
        ) { return nil }
        guard espn.spread.isFinite, abs(espn.spread) > 0 else { return nil }
        guard !ShortSlateCap.isPlaceholderTeamId(espn.spreadTeamId) else { return nil }
        let home = espn.homeTeamId
        let away = espn.awayTeamId
        guard espn.spreadTeamId == home || espn.spreadTeamId == away else { return nil }
        return (abs(espn.spread), espn.spreadTeamId)
    }

    /// Market-line movement shown as Current / Closing line. Updates after the graded line is frozen.
    static func liveSpreadUpdate(
        existing: SlateGame,
        espn: SlateGame
    ) -> (liveSpread: Double, liveSpreadTeamId: String)? {
        if existing.liveSpread == espn.spread && existing.liveSpreadTeamId == espn.spreadTeamId {
            return nil
        }
        return (espn.spread, espn.spreadTeamId)
    }
}

extension SlateGame {
    static func fromDocument(id documentId: String, data: [String: Any]?) -> SlateGame? {
        guard let data else { return nil }
        let kickoff: Date
        if let timestamp = data["kickoff"] as? Timestamp {
            kickoff = timestamp.dateValue()
        } else if let date = data["kickoff"] as? Date {
            kickoff = date
        } else {
            kickoff = Date.distantPast
        }
        return SlateGameDecoding.make(documentId: documentId, data: data, kickoff: kickoff)
    }
}

extension Nomination {
    func asSlateGame() -> SlateGame {
        SlateGame(
            id: espnEventId,
            espnEventId: espnEventId,
            homeTeamId: homeTeamId ?? "home",
            homeTeamName: homeTeamName,
            homeTeamAbbreviation: homeTeamAbbreviation ?? String(homeTeamName.prefix(4)).uppercased(),
            homeTeamLogoURL: homeTeamLogoURL,
            awayTeamId: awayTeamId ?? "away",
            awayTeamName: awayTeamName,
            awayTeamAbbreviation: awayTeamAbbreviation ?? String(awayTeamName.prefix(4)).uppercased(),
            awayTeamLogoURL: awayTeamLogoURL,
            spread: abs(spread),
            spreadTeamId: spreadTeamId,
            kickoff: kickoff,
            status: .scheduled,
            homeScore: nil,
            awayScore: nil,
            winnerTeamId: nil,
            broadcastLabel: nil,
            isNeutralSite: false
        )
    }
}

extension Array where Element == SlateGame {
    var sortedByKickoff: [SlateGame] {
        SlateGameDecoding.sortedByKickoff(self)
    }
}
