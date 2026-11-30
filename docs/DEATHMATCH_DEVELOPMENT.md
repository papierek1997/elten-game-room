# Parallel Power Games and Deathmatch development

## Two checkouts, one repository

- `main`, in the existing `elten-game-room` directory, is the stable Power Games
  line. It contains no Deathmatch integration. Build ordinary releases there.
- `development/deathmatch`, in `work/power-games-deathmatch`, contains the same
  current base plus the unreleased Deathmatch adaptation and its fixes.
  Develop and test Deathmatch here; its GitHub branch is `deathmatch`.
  Publishing source on that branch does not authorize publishing a package
  or merging the game into `main`. Never merge the other experimental game here.

These are Git worktrees: they share history, but each has its own files, branch
and index. Editing one checkout does not edit the other. Do not switch the
stable checkout to the Deathmatch branch to test it, and do not copy complete
directories between the two as a way to synchronize them.

## Starting a task

Choose the checkout before editing. A normal Power Games change belongs in
`main`; a Deathmatch change belongs here. Keep commits scoped so that an
independent shared-code fix can be transferred without importing the game.

To bring finished stable work into Deathmatch, first commit the intended changes
on both sides and check for a clean working tree. From this checkout:

```console
git merge main
```

Resolve overlaps by retaining the current shared contracts and the Deathmatch
extensions. Run tests for the touched interfaces and Deathmatch paths. Do not
restore the author's entire older Power Games tree.

If a fix discovered here also belongs in stable Power Games, keep that fix in
its own commit and, when requested, cherry-pick just that commit into `main`.
Never merge this branch into `main` merely to obtain a shared fix.

## ELTEN testing and packaging

The development tree intentionally uses the same application UUID. It is a
test edition of Power Games, not a second independent application. Do not load
both source trees into the same ELTEN process. Use a designated test profile
for Deathmatch, leaving the main profile on the stable package unless the user
explicitly requests otherwise. Every participant in a Deathmatch network test
must run the same development revision.

Use private tables for these unreleased trials, so regular Power Games users
are not offered a game that their stable client does not have. This branch
does not create an isolated server namespace or change table protection.

Loading code into memory and installing a package are different operations.
Record the source checkout and commit when either is requested. Do not silently
reuse a loader whose source directory still points at the other checkout.

No test installer has been built as part of this setup. When one is requested,
give the artifact an unmistakable `Deathmatch-TEST` name and a separate output
directory. Do not overwrite a stable installer or publish the test artifact to
the normal update channel. The version/build follows the stable base in
the manifest; this does not make the development code a released build.

## Optional developer tools

Deathmatch settings (Ctrl+P at its table) has a Developer category for the host
of a waiting test table when the optional `developer/` module is present.
It is hidden during play, from guests/observers, and outside test tables.
It returns after a match ends. ELTEN developer mode is not required.
It is not part of the general Power Games settings or ELTEN's own settings.
The stored test preferences keep the same local key when moving this category.
Ordinary packages do not contain
the module. Include it only when the maintainer explicitly asks for a package
with developer tools (for example, to send to a tester), using
`ruby tools/stage-release.rb --developer-tools` with the normal staging paths.
A request for a test package alone is not permission to include the tools.
Do not build an installer or publish it merely to verify this switch.

The category sets initial main and seasonal levels (1–1000) and can explicitly
unlock all professions for the next match at the current test table. It does not choose the match mode,
force a private table or duplicate the ordinary match-log setting.
Save first updates the current table using the normal options operation, with
owner, lifecycle, previous-session and expected-options validation, then stores
the local defaults for future tables. A stale editor must not overwrite a new
match, host or options. Cancel does neither. Reset sets the
initial test levels to one and disables the all-professions override for the
next match. It does not erase server records or change an ongoing match.

The host's chosen starting profile applies to every human at that test table.
Creation, joining, the start announcement and G identify test play. Without
XP-table access, a client needs the optional developer-tools edition to enter
Deathmatch, including a test table. Clients with confirmed access can also
join test tables without the tools. ELTEN's developer flag is not the gate.
Table names and privacy are left as chosen.
Simulated XP is reduced in bounded memory for one match (4096 unique rewards,
eight accounts), without a network store or disk outbox. A new match starts
from the configured levels. A late join/host transfer reconstructs the same
test rewards; private-room and bot policies still apply. It is deliberately
not a persistent test account. Real XP services reject marked test rewards.

Match admission and the in-memory simulator belong to the ordinary game code,
not the optional tools. At creation, a managed task reads the account's
`deathmatch_xp` table using the configured progression application UUID:

- Confirmed access creates an ordinary table, ignoring any saved test profile.
- Confirmed permission denial or no configured progression application creates
  a test table only in an edition with developer tools, explaining that no real
  XP will be awarded. An ordinary edition refuses entry with an explanation.
- A connection failure, rate limit, malformed response or missing configured
  table asks the user to retry; it does not silently select test mode.

The table retains its mode and starting profile across option edits, rematches
and host transfers. An ordinary table requires confirmed XP access when joining
and rechecks the starter's access before each match. Reopening an existing
membership also checks admission. Only the tools edition can enter a test table
without XP access. Neither decision depends on ELTEN's global developer flag or access
to Power Games' unrelated registration table. This read check is not proof of
future write success or protection against a modified client.

The tools edition defaults new test tables to levels 1/1, with no
profession override. No readable ordinary profile grants only Soldier. A missing
table permission is never treated as an instruction to unlock professions.
Hiding tools and separating their package is a release-safety boundary, not
protection against a modified client. Source-mode development may load the
optional module from this checkout without building a package.

## Imported scope

The adaptation was supplied against build 244. It has been applied to main
`0493c1f` (build 247), preserving the newer games, quiz changes, menu layout,
chat changes and player documentation. Unrelated Krowa and Thousand refactors
and an old Thousand fixture rewrite were not imported.

The development branch incorporates the current stable sources, plus
the latest bot strategies and CI test corrections. It targets ELTEN 3.0.5.
The local Deathmatch work was preserved before merging the stable branch.
Deathmatch remains unreleased; sharing the stable version number does not
publish this edition or move its features into `main`.

The shared foreground snapshot path and background session runner follow
the stable branch; Deathmatch retains its own realtime timer, input and XP lifecycle.
Custom map content remains in native session metadata, with bounded references
in discovery and event records. The complete metadata budget includes the
tournament marker when present. Map content uses discovery protocol 10,
distinct from server randomness (8) and private card hands (9).

All four Deathmatch modes use the ordinary tournament workflow while retaining
realtime execution. Individual modes support two to eight planned players;
team tournaments use two fixed pairs. Team results sum the members' kills,
while LMS ranks rounds won and King of the Hill ranks control points.
Unlimited-frag matches cannot produce tournament results and are not offered.

Tournament rosters are fixed: late arrivals observe, absent players are not
replaced by bots, and play pauses while a planned player is absent. In a
duel, the shared confirmed-absence policy handles return and the five-minute
forfeit. Multiplayer Deathmatch still waits for the original roster.
The native session's validated tournament
marker survives projection into the game repository; neither a discovery label
nor an unverified marker authorizes entry or a result. Normal tables retain
their existing late-entry and replacement behavior.

Tournament setup and entry use the same XP-access boundary as ordinary
Deathmatch. A tools-enabled test tournament retains its test profile and awards
no real XP. Its profile cannot be changed from an individual match's developer
settings. Other games retain their existing tournament support.

Prepare tournament options through the same `new_game_options` path used at
ordinary start, including the profession-selection flag. Do not relax the
shared exact-options check to accommodate a different start payload. When a
planned player is absent, the waiting message identifies missing players,
not a missing host; this check uses the current membership snapshot, not HTTP.

Snapshot validation must not change doors before the packet passes the normal
sequence and generation checks. Rejected, duplicate and reordered snapshots
cannot update the map. An unchanged character-voice roster is sent at most
once per second; changed rosters, epochs and voices are sent immediately.
The movement, combat and projectile update intervals are unchanged.

The four previously reviewed fixes are retained:

- reliable trigger edges and replaceable held state, without an ever-growing
  queue of automatic-fire messages;
- a 256-door admission budget for custom maps;
- the shared background sound gate for Deathmatch audio;
- life and aim validation before accepting movement sequence numbers.

The author's supplied Polish and English rules are retained without editorial
rewriting. Deathmatch-specific documentation and complete rulebooks in Czech,
Spanish and Russian still need authoring before a multilingual public release.
Existing complete rulebooks for other games are unchanged. Do not hide missing
Deathmatch editions by weakening the all-language rulebook checks.

The subsequent development now includes configurable turning and aim assistance,
reduced Partisan poison, experience and seasonal progression, and King of the
Hill. The progression and campaign contracts, including deliberate limits of
this unreleased prototype, are in [DEATHMATCH_PROGRESSION.md](DEATHMATCH_PROGRESSION.md).
Badges and challenges have configurable definitions and diagnostic examples,
not an approved public calendar. Gamepad support, new HRTF or echo processing,
and a listening-based renaming of footsteps remain outside the approved scope.
Asset redistribution questions in `THIRD_PARTY_NOTICES.md` remain a
public-release concern.

## Verification boundary

Run targeted local tests of Deathmatch and the touched shared modules. Native
multi-account trials are separate from local tests, and neither is a
physical-keyboard or listening assessment. Use the separate diagnostic
application for live progression writes, never production Power Games tables.
Keep test results in an ignored directory or outside the repository; retain
failures as well as successful reruns. Packaging remains a separate task.
