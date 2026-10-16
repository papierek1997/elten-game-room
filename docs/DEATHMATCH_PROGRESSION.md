# Deathmatch development contracts

This is an unreleased extension of the author's adaptation. Do not deploy its
tables or enable ranked play in production without separate approval. The
existing Polish and English rulebooks were supplied by the author; this
technical document is not a replacement for them.

## Personal controls

Ctrl+P → Advanced options stores five personal turning preferences:

- A short press turns by 1, 2, 3 or 5 degrees; the default is 5.
- Continuous turning starts after a configurable hold delay, default 80 ms.
- Initial held-key speed defaults to 90 degrees per second.
- Maximum speed defaults to 540 degrees per second.
- Acceleration takes 0.25 seconds by default. Zero means immediate maximum
  speed after the short-press/hold boundary.

Both speeds accept 1–720 degrees per second; the maximum cannot be lower than
the initial speed. Acceleration accepts 0–3 seconds; hold delay accepts 0–500 ms
(zero starts continuous turning without a delay). Turning is integrated
over elapsed time, not multiplied by the number of frames. Restoring defaults
changes these five values only. Older experimental turn values are replaced
once, when no hold-delay preference has been saved; later custom values remain.
The comma key still turns by 180 degrees.

Aim assistance has three personal settings: stopping on a target with a lock
sound, the sound alone, or neither. The first is the default. It does not
change another player's settings. Mouse movement and the existing 45/90-degree
commands retain their original behavior.

The keyboard brake holds for at most 300 ms while the captured opponent remains
on the current firing ray, including initial short-press acquisition.
Holding the arrow beyond that deadline resumes turning without rearming for
the same target until the ray leaves it. Jumping in place retains only this
already acquired target and does not extend the deadline; landing does not
restart the pause. Initial acquisition and exact hit cues still exclude jumping
targets, as do actual shots. Moving out of the ray, dying, being obscured by a
wall or leaving weapon range releases the brake on the next input update. It does not
track the target or shoot automatically. Resuming restarts acceleration without
accumulating the time spent braking. Releasing the key cancels the brake; a
fresh press deliberately turns past an already acquired target. Mouse input
remains independent of the keyboard brake.

Either Shift can reload without interrupting an already held movement or turn.
This does not enable new movement chords under Shift or leak other modified
shortcuts into gameplay. Jumping targets remain on ordinary radar; exact lock
and shot eligibility still use the original jump rules.

## Training bot

The existing add-computer selector includes a separate `training` choice,
persisted through the same per-bot token mapping as difficulty levels.
The production factory uses `TrainingBot` only for that choice; all existing
levels still use `Bot`. There is no global or account-specific runtime override.
The training bot approaches a living, non-allied human through the bounded
navigation search, sidesteps their aim and occasionally jumps. It uses normal
engine movement, collision and jump commands and never attacks. With no human
opponent it stays idle. Seat reconfiguration updates its human candidates.

The class is runtime source, included in both ordinary and developer-tool
Deathmatch packages. It does not grant access to XP tables or developer tools.

## Aim geometry and weapons

Host presentation keeps exact player positions and angles for the same hit
query as actual shots. Only the transmitted snapshot rounds geometry to two
decimal places. A guest's predicted angle can remain after its one-second
timeout only while the received angle agrees at that wire precision. A real
correction, life change or input reset still discards it. Do not expand hitboxes
or network payloads to hide a presentation discrepancy. For rounded guest
geometry, both the lock sound and keyboard brake require a hit inside the
wire quantization uncertainty: two rounded positions and the rounded angle.
The ordinary nearest-hit query still decides which opponent could be hit;
a marginal closer opponent must not be skipped in favour of another. This
only narrows the cue, not actual shot hitboxes or weapon ranges. Moving players
still depend on network freshness; a cue is not a future hit guarantee.

Partisan arrows still deal 30 direct damage. Poison now deals 3 damage every
2 seconds for 10 seconds, totaling 15 if the victim survives and the effect is
not replaced. Fractional frame times must not lose the final tick.

## Match and reward authority

The existing Deathmatch host simulates combat. Communications carries realtime
input and snapshots; the ordinary session executor records accepted kills,
roster changes and objective scores through LiveSessions. This work does not
replace those paths or make client-side XP an anti-cheat boundary.

At the time a kill leaves the engine, the client captures its participants,
assists, day, levels and private-room flag. It must not calculate them later
from a different roster after a retry. The compact receipt stays within the
existing 64-byte session entry. A stale roster removes the reward receipt,
not the otherwise valid combat result.

Only accepted replay events produce reward rows. The host queues all
beneficiaries; each player also queues their own rewards. A deterministic
event key and first-server-ID reduction make uncertain or concurrent repeated
writes count once. Conflicting repeated data is an error, not extra XP.

## XP policy

The base kill reward depends on victim level minus killer level:

| Difference | Base XP |
| --- | ---: |
| +10 or more | 10 |
| +1 through +9 | 9 |
| 0 through −19 | 8 |
| −20 through −40 | 6 |
| −41 or less | 3 |

An assist needs damage totaling at least 30% of that victim's maximum health
within the last 20 seconds of the same life. It gives 25% of the base kill
reward calculated for the assisting player. The killer cannot assist their
own kill. Team damage does not grant an assist.

Killing the same account on the same Polish calendar day gives 100% for kills
1–75, 90% for 76–100, 70% for 101–150 and 50% thereafter. A private table halves
XP. Any active bot, or fewer than two active humans, disables rewards. Inactive
seats do not count as participants. Removing a bot does not retrospectively
award XP for earlier actions.

Meaningful activity earns 1 XP per minute, with at most 100 credited XP per
day. Combat involvement or varied movement qualifies; turning, one direction
held continuously, and shots into a wall alone do not. This is a gameplay
heuristic, not reliable detection of a malicious client or a hardware macro.
Roster changes reset partial activity. The private-room reduction also
applies here, so reaching the credited cap takes longer at a private table.

All calculations use integer ten-thousandths of an XP point. Do not round
each private assist to a whole number. G reads personal progress from the game field; the
client also explains bot/private-room restrictions and substantially
lower-level opposition.

## Levels and seasons

Main level costs are 200 XP for level 2, then 250, 350, 450, and so on.
Seasonal level costs are one quarter of the main costs. Main XP is never
reset. Seasons start on 1 March, 1 June, 1 September and 1 December in Polish
time, using the shared server clock. January and February belong to the winter
that started the previous December. Keep previous seasonal totals for badges.

Soldier is available from level 1, Berserker from 25, Partisan from 50 and
Mercenary from 75. Both the chooser and the host receiving a remote selection
check the cached level. While profile data is unavailable, Soldier remains
playable. No progression configuration also means Soldier only; it never
implicitly unlocks professions. The optional Developer tools can simulate
levels or explicitly unlock professions only in marked test matches,
as described in [DEATHMATCH_DEVELOPMENT.md](DEATHMATCH_DEVELOPMENT.md).

There is no invented fifth profession at level 100. The proposed 30 minutes
to level 2 and 500–1000 hours to level 100 are calibration targets, not
guarantees made by this initial curve. They require real play-rate data.

## King of the Hill

This is the fourth mode beside free-for-all, teams and last-man-standing.
It uses the new 40×40 Courtyard, with a central 10×10 walkable zone and four
ambient boundary markers. Only this map is offered in this mode. Other
existing maps have not been rewritten.

A single living, active player in the zone scores one point per second;
multiple occupants contest it and score nothing. The first player to 120
points wins. Every completed ten scoring seconds grants 1 XP when the match
is eligible, subject to the private-room reduction. Accepted whole points
survive host transfer; an uncommitted partial second may be lost. Bots head
for the objective but disable XP, as in other modes.

## Storage and campaign definitions

`ProgressionRuntime` is inactive unless explicitly given a separate
application UUID. It rejects the production Power Games UUID in this branch.
The diagnostic tables are `deathmatch_xp`, `deathmatch_seasons` and
`deathmatch_challenges`; no public schedule or badge titles are installed.

Creation and ordinary-table admission probe `deathmatch_xp` in a managed
network task. Confirmed denial or absent configuration selects a test table
only at creation in the optional-tools edition. Without those tools, lack of
access blocks creation, joining and reopening any Deathmatch table, including
a test table. Connection errors and missing configured tables require a
retry instead. The match marker is retained on edits, rematches and host
transfer; restoring access never converts a running test into real-XP play.
This check uses neither the global developer flag nor general registry access.
An ordinary start rechecks the starter's access; a test start without tools
also requires access. It does not continuously
probe every participant or guarantee future writes will succeed.

The core `TestProgression` service simulates marked rewards in bounded memory,
without opening a real store, disk outbox or worker. It is available without
the optional profile editor. Background ticks do not instantiate the real
service; it starts when an ordinary match needs progression. Existing persisted
real rewards remain pending until that service next starts. Test rewards are
never replayed into the real ledger.

UI callbacks only copy rewards into bounded memory. The finite managed worker
handles file locks, atomic outbox writes, table access and profile reduction.
It publishes up to 25 rewards per batch, retries pending work after
30/60/120/300 seconds, honors longer server retry delays, and does not poll an
empty queue. New rewards may be persisted during network backoff but must not
skip that backoff. Local files are isolated by account and application UUID.

An ordinary table exit does not destroy the application-level worker. A forced
process exit or application unload before the first outbox write can still
lose a reward held only in memory. Once persisted, uncertain writes remain
pending until acknowledged. Do not claim crash-proof delivery before adding
and testing a host-supported shutdown/drain contract. Never fix that gap by
blocking gameplay on disk or network access.

Reads advance by actual server IDs until an empty page, not until a short
page. Cached profiles read only new rows, but a cold profile read still reduces
its full ledger. Before long-running public deployment, measure account
history growth and design trusted compaction if needed.

Campaign definitions can describe seasonal modes, level badges, shared XP
goals, personal completed-round goals and bonus windows. Badges appear in the
progress description and can be announced when a player joins. Round markers
give zero XP themselves. A bot's presence makes that round ineligible, even
if humans replace it before the end. Malformed or unavailable optional
campaign data must not discard earned XP or stop gameplay.

The campaign evaluator is a foundation, not an activated public event system:
there is no public challenge screen, calendar, automatic mode restriction or
automatic reward multiplier. These need approved configuration and a further
integration/release step. Diagnostic examples exercise the definitions and
read actual rewards without adding a public double-XP event.

## Verification and release boundaries

Targeted tests cover turning, aim modes, poison timing, levels, receipts,
assists, activity, bot eligibility, session replay, host transfer, KOTH,
pagination, uncertain writes, optional campaign failures and season rollover.
Use native private tables on separate accounts for live tests; report direct
state fixtures and handler-driven input separately from physical-keyboard
play, listening tests and cross-network latency measurements.

Before release, finish the language editions and update the creator-supplied
rules only with the creator's permission. Review asset permissions, production
write authorization and progression trust. The existing client-side protocol
does not prove that clients or the host are unmodified.
