# Tests

The directory structure is described relative to `test/`; run commands from
the repository root. Scenarios are grouped by the owner of the behavior.
Each game has a `games/<id>/` directory; filenames inside it do not repeat the game ID.
Tests of a game's rules, bots, interface, translations and tools are kept together.

| Directory | Scope |
| --- | --- |
| `games/` | Game-specific scenarios, such as `games/spades/planner_test.rb` |
| `models/` | Shared replays, bots, simulation, RNG and state ownership |
| `session/` | Match executor, automatic policies, deadlines and clocks |
| `transport/` | LiveSessions, writes, discovery, synchronization and recovery |
| `realtime/` | Communications channels, delivery, routing, ping and P2P |
| `ui/` | Shared forms, surfaces, history, cards, sounds and shortcuts |
| `room/` | Lobby, table, participants, widget, invitations and notifications |
| `persistence/` | Archives, save restoration and private-answer stores |
| `statistics/` | Statistics, telemetry and presence |
| `localization/` | Shared catalog, encoding, translations and rulebook text |
| `host/` | Native application lifecycle, scenes and host-extension reloads |
| `tooling/` | Runner, generators, compilers, training and packaging boundaries |
| `integration/` | Shared contracts and scenarios spanning several games |
| `tournaments/` | Tournament publication, participation, matches, results and recovery |
| `support/`, `fixtures/` | Stub definitions, helpers and data; no automatic execution |

The `test/` root contains only `run.rb`, `code_quality_test.rb`,
`game_imports_test.rb` and `model_contract_test.rb`: test execution,
code-boundary checks, runtime loading and the reference corpus for all games.

## Running tests

```console
ruby test/run.rb test/games/spades --report tmp/spades-results.json
ruby test/run.rb test/games/monopoly/staged_trade_screen_test.rb
ruby test/run.rb test/transport test/session --list
ruby test/run.rb --suite tooling --list
ruby test/run.rb --suite tournaments --shard 1/4 --report tmp/tournaments-1.json
```

The runner accepts directories, file paths and patterns. It searches directories
recursively, excluding `support/` and `fixtures/`; overlapping selections of the
same scenario are merged, including absolute and relative spellings. The first
spelling is kept in reports. Different arguments, environment or Ruby preloads
are distinct variants; omitted and empty defaults are equivalent. With no
arguments, it selects all scenarios. For parameterized jobs the optional
`:variant` is a public label in progress lines and JSON (for example
`binary/pl`). It is not part of scenario identity; never use private paths,
environment values or arbitrary user input as labels.
During the current cleanup, we run only targeted cases, as required by
the restriction in `AGENTS.md`.

Each script runs in a separate process. The default timeout is 180 s;
`--timeout` allows it to be changed. The runner continues after a failure and writes
a JSON report even for failed runs. With `--report`, each progress line means
that scenario is already in the readable JSON array; earlier scenario logs
are not serialized again. A timeout, failure or skip produces
a nonzero result; `--allow-skip` explicitly permits skips but does not
relabel them as successes. Missing host sources or dependencies are not a success.
Host tests use a single `ELTEN_HOST_SOURCE`; the pin and gem installation
are described in [BUILDING.md](BUILDING.md).

The seven disjoint CI suites (`models`, `transport`, `ui`, `native`,
`tooling`, `integration`, `tournaments`) describe the execution layer. A game's directory
describes ownership, so one game can have tests in several CI suites.
Do not combine `--suite` with a list of paths. `tooling/runner_selection_test.rb`
checks suite completeness and disjointness, as well as default discovery.

CI runs the tournament suite in four disjoint parts. `--shard INDEX/TOTAL`
assigns every selected scenario to exactly one part, balancing the declared
timeout budgets with stable path and complete scenario-identity tie-breaks.
Arguments, environment and preloads are retained and also distinguish variants
of the same file; changing enumeration or hash-key order does not change their
partition. Run all parts to cover the whole selection;
`--list` can inspect a part without executing it. Ordinary invocations without
`--shard` still run the complete selection. Full historical tournament simulations
have longer bounded timeouts in `test/support/suites.rb`; `--timeout` overrides them.

## Adding and maintaining tests

Place a new scenario alongside the game or layer whose contract it checks.
Name it after the behavior, not a build number. Similar cases using
the same fixtures may share a file; do not combine scenarios
that require conflicting global stubs or a fresh process.

Helpers in `support/` do not execute scenarios on import. Extract shared
definitions from `*_test.rb`. Binary aggregates run their children
through the same runner, with separate processes, preloads and languages. In a coverage
report, the aggregate and its children are not independent additional tests.

The owned-worker cleanup regression is a narrow test-subject exception: it loads
the two actual guarded parent definitions to exercise their cleanup, rather than
copying those methods. `tooling/test_fixture_isolation_test.rb` permits only those
two exact imports and rejects missing, duplicated or other scenario imports.
`tooling/local_table_import_boundary_test.rb` verifies no parent case executes on
import and that the direct selected entry point still works. This is not a
general exemption for importing a test as a fixture.

For workspace-local scratch data, require `support/temporary_directory.rb` and
use `GameRoomTest::TemporaryDirectory.create(prefix)`. It creates the ignored
`tmp/` parent itself; a scenario must also work as the first test in a fresh
checkout. Do not rely on a previous scenario to prepare directories. The block
form removes its own directory, while the non-block form retains diagnostic evidence.
Test local-time roundtrips against the current system clock, but use the shared
`support/tournament_time.rb` adapter for specific daylight-saving gaps and folds.
Those cases must run on UTC machines too, without changing Windows time-zone settings.

Multi-round private-card fixtures may opt into
`ClockEventContract::ManualTime` through `PrivateCardGamesTest.create(clock: ...)`
or `NativeRoomHarness.new(clock: ...)`. The same clock timestamps the broker's
ordinary, random and private-pool receipts and supplies each runner's real
`GameRoomSessionClock` adapter through `runner_for`; fixtures constructing a
runner directly must inject `h.clock.session_clock` too.
`PrivateCardGamesTest.tick` checks that paused
runners write nothing, advances five seconds and leaves the next normal tick
to resume play. Use `advance_pause: false` when inspecting the boundary itself.
Do not delete timestamps, disable `GameRoomRoundPause`, busy-loop until wall
time happens to pass, or increase action budgets to accommodate a scheduling
break. Fixtures without this explicit clock retain their existing behavior.
`session/private_fixture_round_pause_test.rb` checks both clock modes, native
receipt time, blocked writes before five seconds and consecutive audited deals.
Fault-injected save tests must assert that the intended read failure was
consumed by each save attempt; a game-rule refusal before the freeze does not
exercise persistence or rollback.

UI-only scenarios that assume a completed auxiliary-table check should use an
explicit `GameRoomTest::ServerTableAccess` state from
`support/server_table_access.rb`, not nil or a stub with only `available?`.
Its `fetch` raises on unexpected I/O. It does not replace the real probe tests
in `room/development_table_access_test.rb`, and must not be used to bypass a
feature's access guard. Keep denied/unchecked feedback separate from successful
menu dispatch and preserve passive widget entry's `announce_access: false`.

Tests owning Open3 children/readers use `GameRoomTest::OwnedProcessCleanup.run`
around their body, passing the arrays they populate. The scope records its own
primary exception before cleanup; an unrelated caller's rescued exception must
not hide a cleanup failure after a successful body. The low-level `call` accepts
an explicitly owned primary error when needed, not an implicit ambient `$!`.
Cleanup still targets only those owned resources, joins them with bounds and
preserves the primary failure while reporting secondary failures.

The checks for one-off Quiz audits requiring external reports and the test
implementation of the old `TurnGate` have been removed. Current checksums,
corrected questions, the book-based Witcher set and the export are in `games/quiz/`.
Fixtures for the old keyboard and host extensions still serve same-process
update regressions; they are an active contract, not an abandoned backend.

Expected-behavior corpora are in `fixtures/contracts/`. The generator creates
Spades histories and decisions from an explicitly specified reference checkout:

```console
ruby test/fixtures/generate_contracts.rb --source REFERENCE_CHECKOUT --write NEW_DIRECTORY
```

It refuses to overwrite an existing directory. A new version requires a review of the differences;
we do not update expectations in response to a failing test. The quality check compares code
with `fixtures/quality_baseline.json`; the check itself is tested by `tooling/quality_checks_test.rb`.

A settled-outcome regression must not regenerate its historical game using the
current bot strategy: the same deal can legally produce different moves and
winners after a strategy improvement. Preserve accepted events from a pinned
reference commit and replay every prefix through the production reducer; retain
the original result assertions and test current bot completion separately.
`tournaments/tile_winning_units_policy_test.rb` demonstrates this separation.

For a human-move performance check publish the actual presentation snapshot
as the game screen does and measure the complete submit/receipt path. A
detached mutable history is a useful recovery control but not the normal
foreground input. Test a competing action on each side of the submitted
row, including an action stored on the server but rejected by the game.
For multi-effect card plays also assert the order of sounds: a capture
and bonus precede the next deal when all three come from the same play.

The `contracts/v1` corpus comes from unchanged `0c86d03` (Ruby 4.0.5, EN).
It covers 30 turn-based games, up to the first 16 legal moves, synthetic participants,
seed 137 and a local secret store. Checkpoints verify replay fields,
action order, the executor and the next eight RNG values without consuming
the game's generator. Historical Categories/Quiz keys based on `String#hash`
are checked against their pattern and normalized to SHA-256 only for comparison.
Battleships, Categories, Krowa, Scrabble and Taboo have only an initial
checkpoint; they also require dedicated choice and data tests. The corpus
does not replace tests of UI, networking, realtime, complete matches or all options.

The separate `v1/kosciane.json` and `v1/balut.json` references cover 16
reviewed transitions each: initial rolls, partial rerolls, third rolls and
scoring by both players. They were added with the new models, not used to
replace any older game's expected state. Complete matches, row/column bonuses,
joint wins, native randomness, saves and replacement remain separate tests in
`test/games/five_dice/`.

`v3/poker_bot_evidence.json` records the reviewed replay hashes after adding
typed public bet/showdown metadata for opponent learning. The original v2
inputs and hashes are untouched. `games/poker/bot_evidence_contract_test.rb`
removes exactly those two added metadata fields on detached history entries
and reproduces all 17 former full hashes, while checking unchanged rule state,
text, actions, events, actor, legal order and RNG. Updating hashes without this
semantic proof is not an acceptable way to validate a strategy change.

Restore archived model fixtures with `PrivateSimulation.from_contract`.
Starting a new table instead silently applies today's first-player, blind or
rack rules to a historical sequence. Check new starts separately with the
live setup path; offline paired training must use the same opening seed.

The sparse v5 replay reference was checked against release `3a83a2d1` on
392 checkpoints of the original eleven traces. It changes 242 full replay
hashes, no recorded action, actor, legal choice, RNG sample or serialized
event. The field-level differences are chess's retained repetition positions;
Solitaire Mahjong's derived board data and event bounds; Five Dice's planning
revision; the explicit winner in Typing Mania; Mancala's sowing-side label;
the settled-deal checkpoint in Hearts, Belote and Jass; Cribbage's go/count
announcements; Darts's roster, round boundary and tie-break notice; and, in
Billiards, the order of two option fields and the final match score in the
exported history. Earlier reference files remain intact.

`fixtures/polish_messages.json` contains independent expected text for
translation regressions, grouped by the behavior being checked. It comes
from existing wording checks and release history; the translation CLI never
regenerates it. It is loaded by `support/translation_reference.rb`.
`fixtures/changelog_checksums.json` preserves the exact wording and order
of EN/PL entries for releases 238–240 as SHA-256 checksums of JSON arrays. Older releases
have expected text in `polish_messages.json`. Changing an expectation requires a review
of the specific entries; compiling translations does not update this data.
The contract for catalogs, manifests and both native ELTEN builders is checked by
`tooling/locale_build_contract_test.rb` using a temporary test application.

`fixtures/quiz/questions.json` stores approved counts, versions, logical
question checksums, excluded IDs and selected media assignments.
Later approved Polish wording edits extend the exact before/after fixture chain
in `support/quiz_editorial_baseline.rb`; keep the old historical hashes rather
than refreshing them. Pin historical pack versions explicitly, not relative to
the current version, and verify that unapproved later edits are still rejected.
`fixtures/audio_ball/recordings.json` ties current recordings to source
files and checksums; licenses are described in `THIRD_PARTY_NOTICES.md`. These expectations
replace the tests' dependency on old reports; they are not automatically
updated when a test fails.

## Select checks from the change

Choose tests before implementation, then update the selection from the actual
diff and its callers. Follow a changed contract through its producer, executor,
consumer and persisted/generated representation. Search dependent fixtures too:
a new regression alone does not cover changed defaults or an older consumer.
The map below provides starting points, not a command to run every listed
directory for every task. Add the affected game's or feature's own scenarios.

| Changed behavior | Starting checks and dependencies | Owning documentation |
| --- | --- | --- |
| New game, rule or variant | The game's directory, a complete default/variant outcome, refusal and deterministic replay; [model contracts](../test/model_contract_test.rb) when the shared model shape changes; [reference scenario](../test/integration/contributor_game_example_test.rb) for the integration pattern | [Adding a game](ADDING_A_GAME.md), [acceptance](GAME_ACCEPTANCE.md), affected rules |
| Shared surface, layout or binding | [Surface framework](../test/ui/surface_framework_test.rb), [catalog surfaces](../test/ui/catalog_surface_contract_test.rb), [press snapshots](../test/ui/press_snapshot_native_test.rb), plus actual affected consumers and text-field scope | [UI](UI.md), [card hands](CARD_HAND.md), contextual help |
| Card-hand order or navigation | [Policy declarations](../test/models/card_hand_order_test.rb), [allowed modes and stale callbacks](../test/ui/card_sort_modes_test.rb), [default/received order](../test/ui/default_hand_sorting_test.rb), [native current-list readout](../test/ui/hand_order_policies_native_test.rb), [interleaved arrows](../test/ui/card_suit_navigation_native_test.rb), plus the changed game's actual initial/received/variant hand | [Required hand-order review](CARD_HAND.md#required-hand-order-regression-review), affected rules/help |
| Dialog, option or list action | [Native choices](../test/ui/choice_dialog_native_test.rb), [application consumers](../test/ui/app_choice_dialog_native_test.rb), or [native option editor](../test/ui/game_option_editor_native_test.rb), according to control; open/edit/confirm/cancel/return with speech counts | [UI](UI.md), [interaction example](GAME_ACCEPTANCE.md#record-the-interaction-not-just-the-result) |
| Execution, pending writes or background work | The owning `session/` or `transport/` cases and [pending-operation UI](../test/ui/game_screen_pending_operation_test.rb); concurrent input, own ACK, refusal/uncertainty, covered UI and close | [Architecture](ARCHITECTURE.md), [background execution](BACKGROUND_GAME_EXECUTION.md) |
| LiveSessions or randomness/private state | [Transport](../test/transport/transport_test.rb), [synchronization](../test/transport/game_sync_test.rb), relevant `live_sessions_*` cases and affected multi-client/game tests; random recipes/private lifecycle tests when those contracts change | [Host API](HOST_API.md), [private state](PRIVATE_STATE.md) |
| Archive, recording or other storage | The owner's `persistence/` cases: validate before side effects, roundtrip, failure/uncertain write, ownership, return/reopen and exact cleanup; also the relevant UI/transport consumer | [Private state](PRIVATE_STATE.md), [architecture](ARCHITECTURE.md), feature contract |
| Invitation, notification or statistics feature | The owner's `room/`, `statistics/` or `tournaments/` tests plus its actual native screen/delivery path; empty/waiting/failure states, identity, expiry, cancel and repeated refresh | [UI](UI.md), [statistics](STATISTICS.md), relevant feature contract in [the index](INDEX.md) |
| Sound or realtime presentation | Affected event/cue and client tests, [optional sound gating](../test/ui/optional_game_sounds_test.rb), manifest/licence checks if assets change; cue order, compound moves, background and resource closure | [Realtime](REALTIME.md), [audio tutorial](AUDIO_TUTORIAL.md), acceptance sound section |
| Bot strategy | Fixed informative positions and counterexamples using identical permitted views/seeds; legal executor decisions and representative completed matches, not just win rate; hidden-input independence where relevant | [Bot training](BOT_TRAINING.md), game's contract and rules |
| Cache, worker, cleanup or performance | The owning correctness tests plus repeated opens/rounds, growing realistic history/data, unchanged refresh, invalidation and failure→retry; compare bounded work/requests/resources as well as elapsed time | [Architecture](ARCHITECTURE.md), [ownership](SNAPSHOT_OWNERSHIP.md), [benchmarks](BENCHMARKS.md) |
| Questions, rules or translations | The respective editorial template in full, source/meaning and complete language review, then affected data, registration, generation/export and native readout if its layout changed | [Quiz template](QUIZ_EDITORIAL.md), [rulebook template](RULES_EDITORIAL.md), [translations](TRANSLATIONS.md) |
| Contributor docs or executable examples | [Documentation contracts](../test/tooling/contributor_documentation_test.rb) and each changed example's behavioral test; update local links and referenced commands together | This guide, [contributing](../CONTRIBUTING.md), [the index](INDEX.md) |

For runtime Ruby changes, include `test/code_quality_test.rb` and
`test/game_imports_test.rb` in the small common preflight. Resolve new quality
findings rather than increasing the baseline merely to accept them. Include
generated-content checks only for the inputs/consumers affected: for example
`ruby tools/compile-rulebooks.rb --check`, `ruby tools/translations.rb check`
or `ruby tools/export-quiz-text.rb --check`. Generation is a distinct step;
`--check` must not silently repair the sources being verified.

For new games and affected player text, the
[text acceptance gate](TRANSLATIONS.md#required-acceptance-gate-for-text-changes)
is required in addition to the selected mechanics tests. CI checks catalogs and
generated sources before running its scenario suites; a failure there is not
evidence that the game tests passed. Do not omit these checks from the local
preflight or call a contribution ready with known failures. Select further
edge cases from the [recurring integration risks](GAME_ACCEPTANCE.md#recurring-integration-risks),
without expanding the task into an unrelated full test campaign.

For a documentation-only change, start with:

```console
ruby test/run.rb test/tooling/contributor_documentation_test.rb --list
ruby test/run.rb test/tooling/contributor_documentation_test.rb
```

Use `--list` on the selected scope to catch a misspelled path, empty selection
or unexpected breadth before executing it. These checks cannot establish
factual accuracy, natural language or whether a new player understands a text;
those need the editorial review, not another regex or a prose score.

For each selection, record why the existing dependent tests apply and which
boundary requires native or authorized live evidence. A local broker is not
the live service. A captured native speech call is not an audible listening
test. If the risk depends on server authorization, real delivery or recovery,
use the relevant live-account scenario when authorized and disclose any gap.
Do not repeat unrelated game campaigns to inflate the evidence count.

Before pushing, rerun the affected checks after the last meaningful edit,
inspect the staged diff and report exact commands and outcomes. Keep CI suite
discovery complete when adding tests. Observe the remote result for the pushed
commit before calling CI successful; local success and matching Git SHAs do
not establish that result. If the run is queued or in progress, say so.
