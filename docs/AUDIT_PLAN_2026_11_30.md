# Stable Power Games audit — 30 November 2026

## Start or resume

Use the [11 November review tracks](AUDIT_PLAN_2026_11_11.md#review-tracks)
for what to check and this procedure for the order, roles and completion
criteria. This is one plan. Updating it does not start an audit.

- **New audit:** start pass 1 from the current local `main` with an empty
  review ledger. Read [AGENTS](../AGENTS.md), [Contributing](../CONTRIBUTING.md)
  and the current [contracts](INDEX.md#maintenance). Record the commit,
  working changes, build, host/API pin, runtime, CI status and exclusions in
  a new ignored `tmp/audit-YYYYMMDD/` directory (use a unique suffix).
  Prior findings inform risk order, never current coverage. Confirm the
  scope and permissions for this run; old approvals do not transfer.
- **Resume:** use the named run's last checkpoint. Compare the working tree,
  dependencies and environment to the recorded snapshot. Retain only matching
  reads and applicable evidence; reopen changed ranges and affected consumers.
  Keep the original pass number and continue at the recorded next step.
- **New control pass:** after completing a pass that required repairs, take a
  fresh inventory and start all source and feature counters at zero. Retain
  still-valid verification evidence separately; rereading a file does not
  require replaying an unchanged live match.

### Historical checkpoint

Status: pass 1 is paused at the user's request as of 4 December 2026.
It resumed on 3 December at `adead200` after the 1 December pause. The
identified stable fixes are included in build 280; this is not a completed
or clean pass. At the pause all 848 production files, 63 documentation files,
42 tool files and the workflow had been read. Of 250,716 test-source lines,
96,232 had been reviewed. Its initial baseline was local `main` at
`3a83a2d11145e213feef182f48f8734720a495a9` (2.0.6.13, build 276).
Only a request to resume that run uses `tmp/audit-20261130/DEC04-CLOSE.md`,
`DEC03-RESUME.md` and the saved range ledgers.

## Scope and responsibilities

1. Inventory the actual local stable sources, not a possibly older remote
   head. Cover games and bots, shared input/presentation, transport, privacy,
   replay, saves/recordings, tournaments, statistics, notifications, content,
   contributor guidance, tooling and CI. Classify maintained logic, tests,
   editorial inputs, generated outputs and media separately. Keep the two
   experimental games out of the audit and out of the stable release.
2. One primary auditor owns changes, verification and the live schedule.
   One independent read-only reviewer derives expectations from player and
   contributor contracts before seeing the proposed fix, then reviews high-risk
   paths and each stable repair with its evidence. No extra agents. Finish
   the whole inventory in each pass. Do not start over or replay unrelated
   games after each fix.
3. Give every game, application feature and shared service an owner in the
   inventory. Map each maintained file to a primary feature, including test
   helpers, fixtures, tools, documentation and CI. Record other consumers as
   dependencies, not duplicate source reads. Assign unclaimed files explicitly.
   Validate generated outputs against their inputs and generators; track data
   and media separately from maintained logic.

## Review one feature at a time

Start with recent regressions and shared high-risk boundaries. Include input
and pending writes, turn and pause transitions, private information, team
and tournament settlement, long reports and realtime delivery. Risk changes
the order, not the scope. Work through each feature with its tests and
[player instructions](#audit-the-player-guide-and-every-rulebook) rather
than leaving these for a separate phase:

1. Establish expected behaviour from the rules, help and actual entry points.
   Record the roles, phases, allowed actions, expected feedback and refusals.
2. Read the model, bot, executor, shared services, controls, output, storage
   and tests together, including their callers and dynamic registrations.
   Follow each relevant action to its visible result and the next legal move.
3. Check applicable variants, recovery, translations, generated content and
   contributor guidance. Exercise the failure and cancellation paths as well
   as success. Record a reason for a genuinely inapplicable check.
4. Reproduce, fix and verify confirmed findings with their dependent tests
   in the same batch. Record what was expected, what happened, the earliest
   divergence, cause, risk and affected consumers. Send the final change
   and evidence for independent review. Track blocked work and continue
   elsewhere.

For example, review Hearts passing with its initial and received hand order,
simultaneous selections, confirmation and privacy, bot choices, native focus
and speech, replay and applicable tournament checks, rules and regressions.
Do not count a hand-order test as verification of the full exchange.

### Compare related games

Before closing a family, compare each member against the same player action
in the same phase. Record intentional exceptions and their rule or contract.

| Family | Compare |
| --- | --- |
| Card hands | Initial and received order, suit jumps, full-list navigation, cursor and hand readout |
| Dice score sheets | Held dice, final roll, category selection, zero and bonus feedback, score navigation |
| Turn-based games | Current turn, score, elapsed time, round end, pause and next prompt |
| Teams | Seating, individual versus team announcements, credited points and winners |
| Auctions | Numeric editing, minimum bid, pending confirmation, rejection and the next offer |

Use the same comparison for shared application actions reached from the lobby,
widget, table or notification. A difference is a lead, not permission to change
a rule. Reuse shared behaviour only where the contracts actually match.

### Audit the player guide and every rulebook

This is required even if no game or documentation changed. Inventory the
chapters of the [player guide](../README.md) and each game's authored
rulebook by language. Include the Polish originals and every supported
translation. Assign these reads to the relevant feature, not to the catalog
compiler. Use the [rulebook template](RULES_EDITORIAL.md) and the
[text acceptance checks](TRANSLATIONS.md#required-acceptance-gate-for-text-changes).
Respect the limits on editing creator-supplied texts; record issues that
require the author's decision.

1. **Start from a player's task.** Read each edition in order as a newcomer,
   then try to find one answer directly from its headings. Can you tell
   where to start, what to select, how to confirm or cancel, what you will
   hear and what to do next? Identify the first unclear or missing step.
   For instance, can you find how to return from a list of answers to the
   question, or tell a score-sheet entry from the points it earns?
2. **Put the answer in the right place.** README covers getting started,
   the title catalog and shared tasks such as joining a table, resuming a
   save or playing a recording. Keep only the game names or exceptions
   needed for those tasks. Put game-specific controls, settings, variants,
   examples, scoring and tactics in the corresponding rules. Move useful
   details before removing duplicates. Keep technical guidance out of both.
3. **Check meaning in both directions.** Compare the instructions with
   actual labels, menus, focus order, shortcuts, F1 help, option links and
   behaviour for each relevant phase and role. Check defaults, units,
   limits, exceptions, ties and the end of play. Work through examples
   against the game. Look for useful actions left undocumented as well as
   directions that no longer work. Investigate disagreements; do not
   silently turn a runtime bug into a documented rule.
4. **Edit for listening.** Read the complete text in each language, not
   just changed lines or corresponding headings. Check grammar, idiom,
   terminology, forms of address, ambiguous pronouns and translation
   artefacts. Introduce terms before using them. Put the goal before the
   exceptions and explain controls where first needed. Split dense
   paragraphs, separate choices into navigable lists and reorder sections
   when a reader would otherwise have to backtrack. Compare the meaning
   across languages without forcing identical syntax.
5. **Verify the final reading.** Reread affected chapters in context and
   repeat the task. Check the contents, links, option destinations, native
   headings, lists and reading order in the player-facing view. Test
   changed examples or navigation where appropriate. Follow the normal
   independent review and verification steps below. Compilation, matching
   paragraph counts and passing tests do not establish natural language
   or completeness. Report native navigation and actual listening separately.

## Interaction and test quality

- **Check both directions.** Trace keys, menus and buttons through validation,
  writes, focus, speech and return. Look backwards for useful actions with no
  reachable entry point. Check normal editing and hidden or disabled states.
- **Try the forbidden action.** For each permission or phase boundary, pair
  a legal action with a similar invalid attempt: wrong turn, spectator,
  expired phase, stale dialog, duplicate submit or private information for
  the wrong seat.
  Check both presentation and the ordinary executor. Confirm no unintended
  write, result, cue or disclosure, then perform the next valid action. Retain
  legitimate prior evidence such as an already authenticated card reveal.
  Where information is hidden, vary only the unseen facts in two legal local
  positions. With the same public history, private view and decision seed,
  neither the player's readout nor the bot's choice should reveal the change.
- **Intersect events that pass separately.** Prioritize boundaries where both
  changes can legally occur: last move and lost acknowledgement, host change
  and late response, next round while a form is covered, simultaneous input
  and refresh. Reproduce relevant orderings locally with controlled clocks
  or delivery; keep a minimal reproducible failing sequence. Check intermediate
  state and each relevant perspective, exact-once consequences and recovery.
  Do not generate an exhaustive Cartesian product or create failures on the
  public service.
- **Test the test.** For each high-risk contract and escaped regression, run
  a known-good case, introduce one plausible fault in an isolated local process
  and repeat without it. Try a missing shortcut, a duplicate award or feedback
  delivered after resume. Identify the assertion that should fail. A crash
  during setup is not detection. If a genuine fault survives, explain why,
  strengthen the test and repeat. Check related consumers. Never copy the
  production formula as the expectation, weaken a check or load faulty
  controls into a real client.

### Generate difficult games locally

Where practical, run hundreds or thousands of bounded, seeded games through
the production rules. Vary player counts, variants, seats and decisions; bias
some runs toward rare transitions. Check progress or a legitimate wait, legal
bot choices using allowed information, card/piece conservation, score and
terminal invariants. At supported boundaries compare continuous play with
cold replay and save/restore followed by the same next action. Do not confuse
passive recordings with resumable saves.

Count visits to the rare transitions being tested. A thousand games without
the target transition do not cover it; construct a legal local case instead.
Record seed, options, initial seats, clock and event order. Reduce failures
to the shortest reproducible sequence you can and keep a regression. Separate
completed, legally drawn, waiting, timed-out and failed runs. Hitting a move
budget alone proves neither a deadlock nor a win. No load or fault injection
on the public service.

## Measure what the player experiences

### Short stalls and long sessions

- Trace input to first feedback and to confirmed outcome separately. For
  realtime events distinguish input, queue, network, receipt, application,
  frame and audio. Use a monotonic clock per client and correlate event IDs,
  never subtract unrelated machine clocks. Follow the [realtime contract](REALTIME.md).
- Report sample size, worst individual events with surrounding activity and
  p95, p99 and p99.9 where supported by enough observations. With few samples
  report actual outliers instead of an unstable percentile. Compare cold and
  warm paths. Correlate stalls with garbage collection, disk work, recording,
  statistics, notifications and bot planning. Vary one candidate at a time.
  Repeat a control with minimal instrumentation: the probe itself can stall
  a frame. Keep heavy stress and repeated fault scenarios local.
- Follow a long match **and** a long session in one process. Cycle room
  creation, joins, exits, rematches, different games, statistics, recordings,
  cancellations and reloads. After work settles, compare early, middle and
  late counts of requests, retained objects, bytes, threads, subscriptions,
  timers, queues and audio channels. Distinguish warm-up from continued growth.
  Leave a deterministic check on repeated work or resource growth after a
  confirmed fix, not a universal CI millisecond threshold.

### Actual game audio

For a reported or affected audio path, capture the test client's rendered
game mix during actual play. Match perspective, geometry, settings and event
timing across builds. Check cue onset, overlap, masking, clipping, tails,
volume and stereo position, including the sounds already playing. Compare
short event-relative windows and individual peaks, not just an average.
Isolate components in a separate control when needed: a louder Pong contact
could be the flight loop overlapping an unchanged racket hit.

Label the capture point, channels, units and any muted output. Keep sample
inspection, playback calls, rendered output and human listening distinct.
Never record unrelated audio or change the user's mixer. Without a usable
capture, mark the acoustic comparison unverified.

### Prove that a simplification or speedup helps

Look for redundant layers, reads, recalculation, obsolete workarounds and
duplication of existing framework or supported host functionality. Verify
dynamic callers, saved formats and required historical contracts before
removing anything. Require a demonstrated benefit, not a smaller line count.

Compare before/after with the same build environment, input traces, clocks,
seeds, seats and options. Check intermediate and final states, accepted moves,
turns, history, RNG continuation, scoring, private views, focus and ordered
cues. For Pong include paddle speed, ball trajectory, input response and the
rendered mix. Record intended differences up front; investigate every other
divergence. Use [local benchmarks](BENCHMARKS.md) for controlled costs, not
as evidence of user-perceived network latency.

## Verify the final change

Use the [change-to-test map](TESTING.md#select-checks-from-the-change).
Run changed-path tests and relevant CI checks (including tooling, rules,
translations and generated assets when affected). Do not run the full suite
without authorization. For a new or relocated regression, check suite selection:
passing a script by its explicit path does not prove CI will accept or execute
it in the intended suite. Distinguish the published commit's CI result from
local results on the working sources.

**Prove the path ran.** Define an observable event beyond the entry point
before the test. For a yearly report check the last page and visible totals,
not just that a worker started. For a stall blamed on recording, confirm
frames reached the recorder during the measured interval. For statistics,
check the [developer-mode policy](STATISTICS.md#development-mode): measuring
with the worker disabled tells us nothing about its cost when active. Use an
authorized isolated control, never bypass a live restriction. A missing
trigger or an inconclusive trial is not a pass.

For changed runtime paths and their actual dependencies, use ordinary flows
on authorized test accounts via ELTEN MCP only, never window control. Cover
representative consumers of shared changes. Complete a match when its result
or cost over time is at issue. Verify the final native interaction after UI
edits; distinguish native events, physical input and actual listening. Protect
the maintainer's client and private data; close only trial-owned resources.
Static or tooling changes need their actual local check, not an invented game.

## Checkpoint and reopen affected work

Keep one short record per feature in the ignored run folder:

> Feature and roles → required checks and shared dependencies → reviewed
> ranges and revision → findings and fixes → evidence and reviewer verdict
> → remaining work or reason for closure.

Close a feature only after its assigned sources and dependent tests have
been read, required checks and reviews passed, and findings resolved. After
each batch compare the actual diff with the inventory. Account for new,
renamed and removed paths. Reopen affected checks even when the consumer's
own file has not changed. For example, a later change to shared hand focus
reopens the relevant Hearts checks, not the entire audit. Retain unaffected
evidence. Record changes to the denominator rather than hiding new scope.

At each batch and interruption, save the pass number, snapshot, reader, file
hashes and reviewed ranges, findings and evidence, open resources and the
next feature, file and line. Report counts and percentages separately for:

- lines reviewed in each group: production, tests, documentation and tooling/CI;
- README chapters and game rulebooks read in full in each language, with
  editorial findings, task checks and technical checks recorded separately;
- features fully checked against their applicable requirements;
- planned local and live checks completed, with outcomes and blockers.

Count overlapping ranges once. A search hit, a green test or an earlier pass
is not a read. Never conflate reviewed test source with executed tests. Keep
initial failures and final results distinct; unavailable checks are not passes.

## Finish

1. Reconcile the inventory and evidence with the final working tree. Account
   for all source ranges, content checks, features, family comparisons and
   reviewer findings. Do not close the pass with unread editions or with
   technical checks standing in for editorial review. List unresolved
   decisions about rules, architecture or host APIs separately. An outstanding
   required check blocks completion.
2. Require one fresh, complete pass with no confirmed defect or demonstrated
   improvement requiring edits. A pass with any repair, including a justified
   cleanup or optimization, is not clean. Complete it before the next pass.
   A stylistic preference alone is not a reason to restart.
3. Carry all verified `main` changes to `deathmatch` and `soundrts` separately,
   including direct fixes, tests, catalogs and docs. Compare each entire tree
   with the final stable revision, explain retained experimental differences
   and verify their own entry points and changed shared paths. A PR list or
   merge ancestor alone is not this check. Power Empires is part of the
   stable baseline from 2.0.7; Deathmatch is not.

Report actual outcomes and limits, including what was not reproduced. This
plan does not authorize a release, push, installation, changes to ELTEN,
server protection, schemas or quotas, or edits to other players' data.
