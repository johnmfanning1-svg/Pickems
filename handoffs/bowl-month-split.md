# Bowl Bonanza pool — Phase 1 handoff

**Repo:** johnmfanning1-svg/Pickems  
**Status (Nov 28–29, 2026):** Stacked PRs **A → B → C → D → F** (functions + iOS). PR **A** is server foundation only.

## Product (John)

- Commissioner picks **X non-playoff bowls** for the league pool; when **Playoff = All**, every CFP game is included **on top** of those bowls (not counted in X).
- **Playoff** setting: **All | None** only (no per-round picker in Phase 1).
- Live leagues may change pool until **first kickoff** if **nobody has picked** (client + rules in later PRs).
- UI names: **Bowl Bonanza** and **New Year's Six & CFP** only — never Mode A/B, Bowl 1/2, ESPN, Bowl Mania.

## ESPN model

- Postseason scoreboard `competitions[0].notes[].headline` is the bowl title or CFP round label.
- CFP games include `College Football Playoff` in the headline; championship includes `National Championship`.
- Placeholder opponents use team ids `-1` / `-2` and display name `TBD` until pairing day.
- The same CFP event id can appear on ESPN week **1** and week **999**; week-999 ids define the playoff set for detection on week-1 rows.

## Firestore / functions (PR A)

| Area | Behavior |
|------|----------|
| `bowlWeek.ts` | `resolveBowlPool`, `playoffInfo`, `eventInBowlPool` (keep sync comment with Swift). |
| `bowlCatalogSync.ts` | Pool filter, `isPlayoff` / `playoffRound` / `eventNote`, `teamsPending`, TBD→real refresh, pick cleanup on team change, prune out-of-pool open games, pool-only `publishBowlGameLockMirror`. |
| `pickLock.ts` | Uncap `gameIds` / `gameKickoffs` for `bowlFullSlate` only. |
| `index.ts` | Pass group rules + week-999 playoff ids into both `syncBowlCatalogSlate` sites; `lockAndScoreWeeks` `timeoutSeconds: 300`. |
| `bowlMemberPick*` | Reject placeholder / wrong team ids. |

## Stack order

1. **PR A** — functions (this doc). Base on `cursor/fix-bowl-bonanza-duplicate-chips-1333` until **#204** is on `main`.
2. **PR B** — iOS pool model + parity helpers.
3. **PR C** — grey-out `teamsPending` games (acceptance test).
4. **PR D** — commissioner pool UI.
5. **PR F** — #203 leaderboard files only when ready.

**No deploy, no merge, no prod writes** until John approves. LGTM reviewer `08a759ef-5c70-44e2-bea7-fcd4b5235d6b`, `priority: true`.