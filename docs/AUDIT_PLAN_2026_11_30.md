# Stable Power Games audit — 30 November 2026

Status: pass 1 is paused at the user's request as of 4 December 2026.
It resumed on 3 December at `adead200` after the 1 December pause. The
identified stable fixes are included in build 280; this is not a completed
or clean pass. At the pause all 848 production files, 63 documentation files,
42 tool files and the workflow had been read. Of 250,716 test-source lines,
96,232 had been reviewed. On a future request to resume, continue from the
saved range ledgers, counting earlier reads only where the source still matches.
Baseline: local `main` at
`3a83a2d11145e213feef182f48f8734720a495a9` (2.0.6.13, build 276).
Use the [extended audit method](AUDIT_PLAN_2026_11_11.md) for whole-source
coverage, review tracks, repair, verification and the single clean-pass rule.
Its old evidence, counts and extra readers do not transfer to this run.
This plan adds the following repeatable checks; it is not a findings report.

## What we cover and how we work

1. Inventory the actual local stable sources, not a possibly older remote
   head. Cover games and bots, shared input/presentation, transport, privacy,
   replay, saves/recordings, tournaments, statistics, notifications, content,
   contributor guidance, tooling and CI. Classify maintained logic, tests,
   editorial inputs, generated outputs and media separately. Keep the two
   experimental games out of the audit and out of the stable release.
2. One primary auditor owns changes, verification and the live schedule.
   One independent read-only reviewer derives expectations from player and
   contributor contracts, reviews high-risk paths and each stable repair with
   its evidence. No extra agents. During a pass finish the inventory; do not
   restart the cursor or replay unrelated games after each fix.
3. Use a fresh ignored run folder, `tmp/audit-20261130/`, for the baseline,
   file/hash and reviewed-range ledger, findings, actual test evidence and the
   next step. A discovered file, search hit, green CI run or previous audit is
   not a source read. Track reviews, test executions, live accounts, native
   events and audible listening separately. Account explicitly for unread,
   deferred or blocked items. Resume from the last checkpoint after interruption.

## Four additional checks

- **From promises to implementation and back.** Start selected reviews from
  the rules, contextual help and actual menu, before inspecting handlers.
  Record who can use an action, where and when, expected feedback and what
  must not happen. Follow the actual key/button, validation and resulting
  focus, speech, state and return. Also look backwards for useful actions
  without a reachable or discoverable entry point. Test text editing, hidden
  or disabled states and other consumers of the same mechanism where relevant.
  Do not assume a translated label or a model action makes a feature usable.
- **Intersect events that pass separately.** Prioritize boundaries where both
  changes can legally occur: last move and lost acknowledgement, host change
  and late response, next round while a form is covered, simultaneous input
  and refresh. Reproduce relevant orderings locally with controlled clocks
  or delivery; keep a minimal reproducible failing sequence. Check intermediate
  state and each relevant perspective, exact-once consequences and recovery.
  Do not generate an exhaustive Cartesian product or create failures on the
  public service.
- **Test the test.** At high-impact boundaries choose a plausible near-miss,
  such as the right feedback delivered after resume, an award twice or shown
  to the wrong person. In an isolated local process verify that the relevant
  assertion rejects it for the intended reason; also check unmodified behavior.
  For escaped regressions record why the previous check could pass and inspect
  genuine sibling consumers. Do not copy the production formula to calculate
  an expected result, relax a test to make it pass, or load a faulty control
  into a real client.
- **Leave a cheap guard for a proven slowdown.** Compare equivalent early and
  late operations on identical inputs. If a fix removes repeated replay, reads,
  server requests or retained listeners, add a deterministic check on that work
  or its growth where practical. Use timings as corroboration, not universal
  CI millisecond limits. Verify behavior and ordering as well as the gain.

## Risk order, verification and finish

Begin with shortcut ownership/text editing, pause/delivery/cursor boundaries,
new multiplayer variants and private/public settlement, then late-game costs
and affected bot decisions. Complete the rest of the maintained inventory,
including proven dead-code cleanup, framework reuse and contributor contracts.
For recurring bugs look for the earliest mismatch, not just the visible symptom.

Update dependent tests with each correction. Run changed-path tests and relevant
CI checks (including tooling, rules, translations and generated assets when
affected). For a new or relocated regression, run the suite-selection check:
passing a script by its explicit path does not prove CI will accept or execute
it in the intended suite. Distinguish the published commit's CI result from
local results on the working sources. For runtime changes verify the ordinary
flow on real test accounts using the ELTEN MCP, never window control; preserve the maintainer's active
client, privacy and production data. Complete a match when its result or cost
over time is at issue. A static/tooling-only change needs its actual local
check rather than an invented live game. Reuse unchanged evidence, and label
any unavailable live check as such.

Finish only after one fresh, complete source pass finds no confirmed defect
or justified improvement requiring edits, all in-scope findings are resolved,
and the independent review and required verification are accounted for. A
pass containing a repair is not clean. Keep rules, architecture and host/API
changes requiring maintainer judgment as explicit decisions. Carry all verified
main changes to both maintained experimental branches, including direct fixes,
tests, catalogs and docs. At handoff compare each entire tree against the final
main revision, explain remaining experimental differences and verify their own
entry points and any changed shared paths. A PR list or a merge ancestor alone
is not this check. Do not release,
push, install, change server protection/schema or alter other players' data.
