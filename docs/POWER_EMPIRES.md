# Power Empires in Power Games

Power Empires is inspired by SoundRTS. The original maps and audio retain
their [source credits](../THIRD_PARTY_NOTICES.md).

## Game identity and compatibility

The game ID is now power_empires. Both participants and spectators need
the same generation of the game. Start a new table after upgrading. Table
actions use the new ID, the private protocol is pg-power-empires-private-17,
handoff is pg-power-empires-handoff-5 and new authority journals use version 23.
Mission saves use version 11. Earlier journals keep the previous detection rules
and earlier hosted battles replay with their original planner.
Strategy 13 starts all commanders together and distributes subsequent planning
over the normal interval when at least three computers play. The seat list
and seed determine the phases, including after a handoff. Version 22 keeps
strategy 12. On local projects scouts can seek public claim points and wait
on hold objectives. Field troops use observed opponents and known routes
after opening restrictions and home defence. Thresholds must be met before
their claim point becomes an objective. Check map offers optional land-route
warnings for resources, starts and claim points. These never prevent a test.
Hold timers include units present at setup. First-entry triggers still need
an arrival. Notice diagnostics count delayed deliveries, merged entries,
expired speech, queue overflow and cooldown suppression separately.
Strategy 12 checks for at least three armed flyers over a known deposit
on the home land network. During that blockade the commander conserves
materials for ranged troops and uses temporary dragons before they expire.
When pursuing dragon summoning, it reserves up to four field mages for
combat before assigning any new rune circle guards. When their exposed
objective is visible and adjacent, the summoned dragons prioritise it
over a stronger patrol to the side. Normal opening delays still apply.
A local depot run in the home sector can proceed despite
nearby dragons only when the visible hauling area is outside fire and
splash range. Enemy-held deposits and unsafe roads remain excluded.
Version 21 handovers retain strategy 11. Run commander_blockade_test.rb,
original_maps_test.rb and session_handover_test.rb to verify these rules.

In new skirmishes, commanders with a working mage tower assign workers to
known, reachable stone deposits and train stone golems at the normal price.
Commanders check known routes and budget both repair crews through their
next planning turn. A small workforce reserves the price of a replacement
worker unless one is already funded. Housing shortages and a missing town
hall also take priority over maintenance. Repairs prioritize buildings below
30% health until they reach 50%. Workers reconsider danger and funding
before continuing, and can return to gathering.
Older handoffs replay the strategy that originally issued their orders.
The PowerGames application UUID is unchanged. Personal campaign progress,
mission slots and presentation settings are copied on first use. The original
files remain available for rollback. Old battlefield recordings are read using
their original numeric cue IDs. New recordings use the new game ID.

## Losing the economy

Ordinary elimination matches distinguish a surviving field force, a last
line of armed buildings and an automatic defeat when neither recovery nor
combat is possible. The referee counts workers, funded recruits, available
housing, trainable units and resources recoverable by cancellation. The first
two changes appear in Alerts and All. The final cause also appears in the
defeat window or the match result. Simultaneous losses are evaluated together.
Speech never controls simulation time. Campaign objectives remain separate.

## Observed impasse repairs, 10 December 2026

Strategy 8 retains a locally observed attack target while taking a detour
around a missing direct passage. Losing sight preserves only its last known
sector; re-observation, loss of a route or the operation's retreat can end
the engagement. The planner still uses the player's seat boundary and never
reads hidden enemy positions. A loaded air transport without an overseas
objective or unexplored frontier unloads on observed safe land. An empty
carrier does not load the same troops again without a destination.

Hosted journal 15 and private dialect 16 identify this revision. Journal 14
continues with strategy 7. Restoring the recorded swk2b impasse reproduced
its old AI digest; switching only the planner then completed that battle.
This regression is evidence for that impasse, not a balance guarantee.

A passage observed from either end updates cursor access from both ends.
Outside current sight, old fortifications remain memories rather than fixed
geography. Tab includes closed exits and visible enemy building directions.
Remote continuation pages preserve fresh boundary observations, while the
long-lived navigation cache still retains only static geography.

RTS participant-fate entries are anchored once among the table's received
native history. Later chat no longer appears before the same old defeat.
Other clients retain their local-record presentation. No new public chat or
server event is created for these private presentation entries.

## Opening pressure and remembered geography

Strategy 7 postpones advanced skirmish offensives until 8/6/4 game minutes
for easy/normal/hard. Heavy, magical, flying and naval combat units remain
available for settlement defence. Air landings wait for the same deadline;
ordinary ground expeditions retain their 4/2/0.75-minute opening times.
Prices, starting forces and unit statistics are unchanged. Hosted journal
14 and private dialect 15 identify these decisions for replay and peers.

Arrow navigation remembers fixed land connections, including missing ones,
after sight is lost. A remembered wall/earthwork/gate does not permanently
close the cursor's route. Actual troop movement still uses current obstacles.
Wrapped map connections are explicitly carried through local and remote
views: on two-row JS10, a south exit must not also become a north wrap.
The remote navigation cache retains only disclosed geography, no live army
data, and clears on reconnection or observation-perspective changes.

Power Empires lives on the separate GitHub branch `soundrts`. It is available in
the lobby of that branch only. Synchronize shared changes **from** `main`;
never merge this branch into `main` or `deathmatch` to publish those changes.
The normal Power Games installer is built from `main`.

## Current experimental build

### Dragon growth and landing

Select a dragon and use A or Shift+A to choose Fold wings or Spread wings. Each change takes 3 seconds of game time. The dragon stands still and cannot attack during the change. On foot it follows land passages, can enter caves and is vulnerable to infantry. It needs land to touch down and permission to fly in the current sector to take off.
Stopping a transition leaves the previous movement mode in effect.
The dragon retains its identity, health and attack cooldown. Taking off
restores the original flight speed and damage. Folding wings does not
grant access to transports or garrisons.

A young dragon occupies 3 population slots. At 6 minutes of game time it becomes an adult, at 15 a great dragon and at 60 a legendary dragon. A great dragon needs a fourth slot. Growth waits until that slot is free. The legendary dragon still uses 4 slots. Summoned dragons stay young. V reports age. Selection and V list the group from legendary to young. Growth appears in Economy and a lack of room also appears in Alerts. As the dragon grows it gains health, armor, range, flight speed and a faster attack. On foot it keeps its armor and health, moves at 1 m/s and deals half damage every 4 seconds at up to 4 m.

| Stage | Minutes since hatching | HP | Armor | Damage | Range (m) | Flight (m/s) | Attack interval (s) | Slots |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Young | 0 | 30 | 0 | 4 | 4 | 1.75 | 4 | 3 |
| Adult | 6 | 40 | 0.5 | 4 | 5 | 2 | 3.5 | 3 |
| Great | 15 | 55 | 1 | 6 | 6 | 2.25 | 3 | 4 |
| Legendary | 60 | 70 | 1.5 | 7 | 7 | 2.5 | 2 | 4 |

An older dragon gets the first available slot. Training reservations take
precedence. Maturing preserves missing hit points, the public number,
current orders and attack cooldown. Conversion preserves the birth tick
and transfers the current population cost. Recall uses that same weight.

In flight, every dragon sees its own sector and up to eight neighbors. Great dragons also see individual objects up to 18 m away and legendary dragons up to 24 m. They detect dark archers and submarines within 7 m and 18 m respectively. Each distance is measured from the dragon to the target. Only legendary dragons use telepathy to see inside caves from the air. Other flying units can locate caves without seeing their contents. On foot all dragons have normal land sight without detection. Sight and detection are shared by allies. The bonus radius never removes sight of an adjacent sector on growth.

### Conversion, abandoned armies and group searching

Conversion approaches to 12 metres, then channels for 6 game seconds plus
2 per housing place beyond the first (minimum weight one). An empty active
building takes 20 seconds, an abandoned one 10. Only empty targets
are eligible; Runic circles remain immune. The 150 mana is spent at channel
start, without refunds. Damage does not interrupt the channel; death, a new
order, lost target/ownership or range does. Recognizing targets report every
new attempt, including same-tick retries, in Combat and Alerts. A successful
capture produces a normal loss notice without death effects or a kill score.
The captured troop withdraws to the priest; its former team ignores it for
automatic targeting for 2 game seconds. Explicit attacks and area damage
remain possible, and its own attack ends this grace period.

Surrender transfers surviving completed assets to a distinct neutral owner,
preserving participant and alliance identity. Buildings become inactive;
foundations, upgrades and production/research queues are discarded. Building
guards disembark, retrying once per game second if no landing space exists.
Vehicle passengers remain aboard. Abandoned troops defend only after attack,
while other armies ignore them unless explicitly ordered to attack. Mobile
assets quietly desert in five batches over five game minutes; passengers
leave with their carrier, with no corpses or combat scores. Captured units
leave this schedule and captured buildings resume normal operation. Existing
map-authored neutral armies, including JS11, are not treated as abandoned.

Search for the enemy is one authenticated group order for up to 256 troops.
It uses a shared observed chart, remembered resistance, a slowest-member pace
and melee/ranged/support ranks. Target effectiveness and health inform its
strength estimate. Losing groups withdraw along their trail; melee covers
the rear. Victory requires regrouping and an 8-game-second pause. Retreat
adds no such pause. An unchanged losing engagement is excluded until strength
or observed resistance improves. No safe route produces one Combat/Alerts
notice and a waiting group. Exhausting reachable terrain ends the command;
Behavior can enable another circuit. Rank projections are shared per group
and tick, rather than recalculated for every pair of troops.

Planner strategy 6 responds to observed invisible enemies or unexplained
damage by paying for detector transports and positioning them near threatened
sectors. Easy starts this response after four game minutes. It cannot inspect
hidden units to choose this response and does not change neutral map armies.

Hosted journal 13 introduced these simulation rules; current skirmishes use
journal 15 as described above. Mission journal 10 is unchanged.
Earlier journals retain instantaneous conversion, earlier surrender behavior
and their original planner. Participants must use matching packages with
private network dialect 16. Source tests cover interrupted and repeated
conversions, neutral self-defence and desertion, formation and safe-route
failure, detector decisions, native menus, translated announcements and replay.

### Magic protection, Recall and fortification orders

Recall costs 150 mana and uses housing points (at least one per unit). Its
capacity is `max(12, floor(72 / (d + 1)))`, where `d` is the rounded-up
straight-line distance between sector centres, at least one. The limits at
one through five sectors are 36, 24, 18, 14 and 12. Candidates are ordered by
distance to the selected point, unit number and identity; those exceeding
remaining capacity are skipped. Loaded transports are excluded from area
Recall. Pointing directly to one own loaded transport uses the same order
for 200 mana and moves that vehicle with all cargo, without other units.
Only a successful transfer spends mana. The campaign keeps its 130 infantry
and now explains recalling them in batches.

Protection from magic is researched in a temple for 50 gold in 120 seconds,
requiring a mage tower. It gives priests a 100-mana spell protecting own and
allied troops within six metres for 20 game seconds. Its 50% reduction follows
those units and covers regular magic, the magical part of dark arrows and
damaging spells, but not physical damage or incendiary fire.

A runic circle costs 30 gold and 10 timber, takes 120 seconds, requires a
temple and a meadow, and has 300 health with no armor. Construction also
requires an own mage or priest in its sector, outside transport or garrison.
Their absence pauses work without losing materials or progress; their return
resumes it. A completed circle has one post accepting only a mage or priest.
The keeper neither attacks nor casts nor heals. The aura costs no ongoing
mana, but exiting, including escape from destruction, leaves the keeper at
zero mana. Empty circles provide no protection. A circle cannot burn or be
converted; it does not prevent conversion of other protected targets.

Occupied circles protect own and allied troops and buildings, including
themselves, within 12 metres. One to four overlapping sources give 25%, 45%,
57% and 65%; further sources add nothing. The stronger of this combined aura
and the priest spell applies. Active circles are indexed by sector and damage
queries cache their result for the current tick and target position.

W/Shift+W includes circles in Fortifications. A/Shift+A on that group offers
group manning, dismissal and eligible tower, gate and wall upgrades in the inspected sector.
Enter executes the selected order. Enter without an order still opens the
individual list. Each building validates its own candidates and each tower
pays for its own upgrade. Circles reserve their eligible keepers before other
posts take remaining troops.

On Fortifications, A and Shift+A cycle orders for the viewed sector. Tab switches to manning or dismissing all posts across the map. Each building uses troops in its own sector. Enter without an order opens the list of structures. There Tab shows watchtowers awaiting an upgrade. Check the full cost and any shortfall before a group upgrade.

Select a keep or castle with W. Use A to choose an empty guard or cannon tower in its sector and press Enter. A keep takes two towers and a castle four. Each attachment costs 2 gold and 2 timber. Once an idle worker reaches the tower it takes 30 seconds for a guard tower or 40 for a cannon tower. Two workers halve this time. Work waits if no worker is free. The tower stops shooting during the work and the stronghold can still recruit. Cancelling forfeits the cost. The attached tower leaves the map and fires from the stronghold. It adds its health, retaining damage, and four posts. Select the stronghold separately with W.

An ordinary move under fire ignores unarmed empty buildings other than barriers.
Focus fire and attack moves retain their targeting rules. Journal versions through
19 keep the original movement behaviour. A worker without an accessible depot
keeps the cargo. A single warning identifies the resource and collection area.

Raise the dead now accepts a destination from the map: a necromancer walks
within range of the bodies and casts without another confirmation. Travelling
spends no mana; cancellation and an expired or missing target do not charge
the spell. Previous self-cast commands remain valid for older recordings.

### Speech queue: agreed PowerGames-only trial

Campaign and table fields separate deliberate reads from automatic speech.
All automatic notices use native `speak(text, stop: false, break_sequence: false)`,
including first attacks, capitulation, elimination, own defeat and final results.
Delayed network order receipts and automatic unit-following readouts also queue.
Deliberate keyboard reads retain native interrupting speech, cancelling the
synthesizer's pending texts without erasing their channel-history entries.

This trial replaces the earlier interruption exceptions by agreement with the
player. No ELTEN or NVDA code is changed. The installed ELTEN 3.0.6 BETA 1 NVDA
output has no reliable utterance-end signal (`speaking?` returns false and a
trailing indexed `CustomCommand` can be skipped). Plain-text native queuing was
verified in the installed host and confirmed by the listener. We use that queue,
not duration estimates, terminal speech markers, polling or a host patch.

Before native submission, the bounded pending queue prioritizes participant
outcomes chronologically, then first-attack alerts, then ordinary notices.
Outcomes do not expire and own defeat does not erase other outcomes. Battle
completion drains remaining outcomes once before the result; pending ordinary
speech is discarded, with history retained. Covered/background ingestion stays
silent. Results are persistent native multiline readouts whose initial automatic
announcement queues; deliberate refocus/navigation still interrupts. Table
foreground progress presents the result even while the chat field is selected.
The common table presenter does not announce the same result a second time.

The existing economy lifetime is 12 simulation ticks (three game seconds),
checked before submission. A text already handed to the native queue cannot be
individually expired or reordered, so a long read can delay it beyond that age.
Likewise the three-real-second loss spacing is between submissions, not a
guarantee about actual playback start times. These host limitations are accepted
for this trial. No application-owned speech worker or extra timer is introduced.

The authority marks the first incoming attack per sector, and the next attack
after 240 simulation ticks without incoming attacks, with optional sixth notice
element `true`. Existing five fields remain unchanged; remote seats accept the
Boolean only for incoming attacks. Misses refresh that timestamp too. This flag
changes selection before submission, never interrupts already queued speech.

Regression coverage: `automatic_speech_native_test.rb`,
`campaign_result_native_test.rb`, `speech_priority_test.rb`, and the existing
alert, loss-window, remote-seat, battle and native field tests. Native tests
capture actual host `speak` flags against a controlled speech output; they do not
claim a new listening acceptance on the user's voice configuration.

### Published experimental baseline

This revision is based on Power Games 2.0.6.19, build 282. It adds per-bot
difficulty, event channels, clearer orders/production feedback, guarded
earthworks and shores, delivery-and-return orders, paused research/building
upgrades, and the fleet/fire rules described below. Keep all test participants
on the same revision; it uses private battle dialect 13, handover journal 12
and mission format 9. Handover journals through 11 and mission formats through
8 retain the previous behavior after an automatic repair interrupts gathering.
Handover journals 4–8 and mission formats 5–7 retain
their earlier magic rules, without runic circles, priest protection or limited
Recall. Handover journals 4–7 and mission formats 5–6 retain
their previous deposit/depot choices. Handover journals 4–6 and mission format
5 also retain the previous construction and automatic repair rules. Journals 4
and 5 also retain their original bot strategy. Journals 6–9 retain strategy 2;
journal 10 retains strategy 3, journal 11 retains strategy 4, and new skirmishes
use strategy 5. Scripted campaigns keep their authored planner.
It is a source-branch test build, not a new official Power Games release.

Strategy 4 reserves two field workers for the economy and recalls excess
worker scouts after losses. Buildings no longer count toward the second scout.
Deposit assignments check the known hauling route as well as the deposit;
workers avoid observed armed contacts near that route. These checks use the
bot's chart, never hidden world entities. A blocked remembered passage is
approached from its reachable side so its obstacle can become a legal visible
target. The planner also drops unreachable objectives and obsolete flanking
stages, ignores unrelated passing workers on its approach, and upgrades a hall
to a keep before waiting for a siege workshop. Earlier strategies retain their
original choices when replaying a journal.

Strategy 5 ends a worker's peaceful retreat on reaching safety when no known
safe resource job is available. It keeps a valid retreat already underway, but
does not send a sheltered worker back and forth between neighbouring sectors.
Newly observed work can resume gathering normally; danger at the worker's own
position still triggers withdrawal. Prices, visibility and risk thresholds
are unchanged.

A defeated participant receives a persistent native readout with Watch the
battle and Return to the table. The existing progress timer is reattached to
the dialog and then to its parent, so there is no second simulation clock.
Defeat is retained in the event buffer without a duplicate automatic reading;
public eliminations and capitulations also appear once in table history.
The participant's identity and map visibility remain unchanged. After defeat,
read-only army queries may address a chosen surviving ally; authenticated
authority checks reject a live participant, an enemy target and arbitrary
observers. Target changes invalidate old roster pages and producer details.
Without a living ally, only map browsing remains. Ordinary observer arrivals
continue to use the table's existing observer-view policy.

Tab reports damaged building health rounded down to ten-percent bands,
using “below 10%” for the lowest band; full-health buildings remain concise.
The optional ninth object-row item carries that band to guests. Recruitment
blocked by an active building upgrade names the reason. A fire announces its
onset once; higher intensity does not repeat the same sentence. Killing passing
enemies from an owned sector without an incoming attack contributes to minute
progress reports but does not repeatedly announce that the sector was defended.

An online table has at most eight playing seats, humans and bots combined.
Maps with more starting positions use the same eight-seat limit in the
creator and on the host. This does not remove neutral factions from a map.

For joint playtesting, cover these paths:

- Add bots with different difficulties and change one before starting.
- Recruit while research or a building upgrade is paused, then resume it.
- Garrison an earthwork, cross a shore, deliver troops and return with any
  passengers who could not disembark. Try crew changes and spells on board.
- Compare a defended sector with a captured one; wait for 15 seconds of peace.
  Three separate incoming attacks in a minute should warn about harassment,
  with reminders no more often than every 30 seconds during further attacks.
- Use A/Shift+A to open Building for selected workers, search by name, confirm
  once or cancel with Escape. The first list contains unlocked, placeable plans
  even without resources; native Tab opens the full catalog. Both lists follow
  development order. F10's Group building orders preference restores
  the flat list and is shared with the campaign, not other table participants.
- Worker work orders follow Building directly. Behavior groups automatic
  gathering, automatic repair and stance. Attack-move, patrol, focus fire,
  block and hold are offered only by offensive workers; soldiers in a mixed
  selection keep their own eligible orders.
- Building reserves materials when the order executes. A remote foundation
  appears only when the first assigned worker enters its sector. Automatic
  meadow choice minimizes squared distance from that arrival point, with the
  packed point as a deterministic tie break; an explicit plot remains binding.
  Group and queued group orders share one project. Cancelling all assignments,
  losing the last assigned worker or finding the site occupied refunds once.
  A queued member retains a paid project while completing an earlier task.
  Pending projects reserve IDs, not map objects, vision or prerequisites.
- Automatic repairs rescue buildings below 30% health up to at least 50%,
  sharing workers across emergencies, then finish ordinary repairs. A new
  uncovered critical building can interrupt a rescue already above 30%.
  Explicit single-target repair remains binding. Local automation and Work
  here stay local; Repair all retains its own reachable-building scope.
  Per-worker reviews are spaced by four simulation ticks, with shared site
  candidates and stable assignments between reviews. Death, conversion,
  retasking and boarding release assignments.
  Nearby automatic repairs retain the interrupted gathering order, including
  a specifically chosen deposit. Completion or disabling automatic repair
  restores it only if the deposit, route and a suitable depot remain usable.
  Already carried resources can still be delivered after depletion. A manual
  replacement order discards the suspended job. The record is bounded to one
  order per automatically repairing worker, with the same lifetime as its crew.
- General gathering orders choose a live deposit of the requested material
  in the target sector by its shortest available hauling route to a suitable
  completed allied depot. Distance follows the land flow, including blocked
  passages and wraparound exits, with local legs through passage centres;
  lane offsets and movement speed do not affect the ranking. Equal distances
  use the deposit's stable packed point ID, not its changing array index.
  Delivery chooses a depot using the same distance, then its entity ID.
  Explicit resource points remain binding and an extraction already underway
  finishes before reconsideration. Without any depot, gathering retains its
  existing collect-and-wait behavior. Cached route geometry and deposit choices
  are shared within a simulation step; an exhausted cached node is reconsidered
  immediately for subsequent workers. These choices do not use match RNG.
- W/Shift+W includes one Fortifications entry with total occupied/capacity posts.
  Enter opens earthworks, walls, gates and defensive towers; individual entries
  keep their occupancy and location. The mage tower remains outside this group.
- Check research progress with V, including while paused for recruitment.
  Available building orders state costs; blocked ones state prerequisites first.
- Join during a battle with and without spectator viewing enabled. Surrender
  without leaving the table and switch permitted observer perspectives.

Targeted simulation, native-control, five-language, staged-package and replay
checks accompany these changes. A version-5 recorded battle replays all 125
human orders and regenerates the same computer-command digest, final armies
and resources at tick 14341. The journal and personal diagnostics are not
part of this repository. Independent two-player acceptance and competitive
balance testing of this revision remain outstanding.

The opening sector introduction also runs on the first active map update after
silent table attachment. Garrison occupancy precedes the sector in selection
speech; partial boarding distinguishes accepted passengers from a full refusal.
Ordinary economy notices older than three seconds stay in history without
being spoken automatically. Combat progress reports list types and counts of
newly neutralized enemies, including buildings, once a minute; the closing
sector report counts the whole engagement by unit type.
In a standard skirmish the last armed tower counts as a surviving settlement. Mobile units alone cannot replace a settlement. Maps with explicit defeat triggers retain them.
The general quality check uses the unchanged repository baseline. The
commander's scouting decisions use the same seeded shuffle in Ruby and
in ELTEN, including after a host handoff.

Skirmish commanders can suspend military autorecruitment
to fund research or siege equipment without cancelling already paid recruits.
Visible fortifications encourage forge/workshop development and catapults.
An investment has a bounded saving period, and threats near home release the
reserve and the opening recruitment cap for defence. Economic decisions and
enemy estimates still use only the commander's own observed seat data; unit
prices, health, weapons and resource income are not increased for the computer.

Strategy 3 recruits workers against observed reachable jobs, shortages,
hauling distance, idleness and housing reserves. Planning ceilings are 8/16/24
workers and 1/2/3 economic bases, not free population or starting assets.
Easy researches later and sends no dedicated scout. Normal/hard reconnaissance
starts after 60/30 game seconds; first expeditions still start no earlier than
240/120/45 seconds. Persistent scout orders suppress combat during movement
and waiting, without preventing an enemy from attacking the scout. A lost scout
can be replaced from a gathering/waiting army so stale intelligence cannot
permanently freeze that army.

Expeditions compare known unit types, durability, weapon rates and matchup
limitations, gather their force, and retreat from an unfavourable fight. Retry
requires reinforcements or a newly observed reduction in the actual contact
that caused the retreat. Hard can stage two approaches over known roads and
leave healthy ranged units to cover wounded troops. Separate connected land
components keep newly landed troops independent of recruits on the home island.
These are deterministic heuristics; they do not prove a general win-rate gain.

Defence construction uses observed threats near owned supply sites, spare
resources and bounded building targets. Easy/normal do not assign ordinary
garrisons; hard fills available fortification slots and replaces casualties.
Workers and spellcasters needed for circles are not used as ordinary guards.
Stone-wall upgrades require a known alternative path around the closed exit.
Runic circles are separate: all levels can develop their prerequisites,
prepare a keeper on an available site, build and occupy them; priests can
research and cast Protection from magic through the ordinary paid commands.
Difficulty labels in Users are refreshed from each bot's table setting.

An active runic circle has a short positional cue (asset `power_empires_6114`),
scheduled by the existing bounded building ambience. Empty and unfinished
circles are silent. Releasing the keeper or leaving the audible neighbourhood
closes that ambience voice; the normal effects-volume and enable gates apply.
The Freesound recording has its own CC0 attribution in
`LICENSES/SOUNDRTS-AUDIO.txt`; it is excluded from the upstream-bank importer.

Orc pig farms use their own short, non-looping ambience (`power_empires_6115`).
Human farms use feeding hens (`power_empires_6122`). Both retain their
network codes and share the same visibility, damage and volume rules.

Tab and Shift+Tab give the position of each visible unit or building within
its sector, using the same nine regions as the zoomed map. They describe the
current location regardless of heading. A group count or an object without a
known position gets no direction. W, Shift+W and the Fortifications list also
give the position of owned buildings after the sector coordinates.

X reads timber, followed by stone when the economy includes that resource.
The economy menu uses the same order. A zero stock is reported even after a
quarry becomes a meadow. Gold and housing retain their separate shortcuts.

Human town halls use the market ambience A (`power_empires_6116`).
Keeps use gates with voices in the distance (`power_empires_6117`).
Castles use a feast (`power_empires_6118`). Both human and orc barracks
use a muster (`power_empires_6119`). Orc great halls use the council
(`power_empires_6120`). The workshop uses the wheelwright's saw (`power_empires_6121`).
Replays resolve retired IDs to current sounds. The former shared hall ID
maps to the market because old events do not describe the building type.

For the current feature-by-feature comparison, including player controls and remaining differences, see [Power Empires comparison](POWER_EMPIRES_PARITY.md). Dated checkpoints below describe the build tested at the time.

This is the design and acceptance contract for the adaptation, not a list
of features already released. A standalone simulation, an asset inventory
or a working first mission is not a release candidate. Do not add a preview
entry to the public lobby or replace the maintainer's running copy to test it.

## Ordinary Power Games table, 24 November 2026

Skirmishes and the solo campaign are available from the normal table creator.
The current bank includes selected soundpack recordings, stock effects and
original production counts where the mod has none. Two real accounts transferred a running battle
through the roster menu, continued playing and recorded one final result.
A second game covered the host leaving and returning to their army; a third
covered two changes of host with four active bots. Player selections and control
groups stay local. No army state or private orders are published to the table.
See [the comparison and test limits](POWER_EMPIRES_PARITY.md); the figures below
are from earlier stages and are not the contents of the current sound bank.

## Private verification checkpoint, 24 November 2026

Two muted ELTEN accounts completed a full skirmish on separate native game
fields. One player assigned workers independently, constructed a farm and
barracks, set a repeating infantry order and won with a rally point. Both
observed the same result; only the host committed it. The table stored two
records (start and result). Separate trials exercised guest return and
confirmed transfer to a new host, including an already paid training cycle.
This was one computer and one network, not a human listening test or a
release test through the public Power Games lobby.

The test bank contained all 47 files from the pinned mod and 24 explicitly
mapped stock fallbacks. Each of the 71 opened and started playing through the
native ELTEN backend on both muted test profiles. Sound 1093 is retained as
supplied, without a made-up gameplay trigger. Footsteps cannot displace a
settlement alarm when many sectors are active. The recordings have since been
added to the release assets. The preparation tool records the source and both checksums
for each file.

All twelve original campaign missions and the optional outpost can be finished
through player orders. In a native campaign form the first victory unlocked the
second mission, including after reopening the campaign; leaving early does not
unlock a chapter. The map, objectives, selection, economy and help were checked
on both muted profiles using the compiled EN/PL/CS/ES/RU language selection
(English uses the source text). These checks do not cover a full multiplayer
release, an involuntary loss of the host, or subjective sound balance.

New missions open a persistent native briefing before constructing the audio
bank, battle or realtime progress owner. Enter on Start mission begins play;
Escape returns to mission selection without advancing time or saving progress.
The acknowledged briefing is recorded once, without repeating it over live
combat. Resuming a checkpoint retains the existing resume introduction.
Mission briefings state the current objective before the narrative. The first
mission explicitly asks for a second farm and a barracks; one farm already
exists. F9 repeats the current objective. After a mission, a focused native
read-only text field retains the outcome and statistics. Tab reaches Close and
Save battle replay, Shift+Tab returns to the result, and Escape closes it.
Saving a replay leaves the result open. With recording disabled, the same
result remains available without the save button. The native regression test
checks focus, navigation, saving and closure in all five interface languages;
this is not a human listening test. The fallen-riders briefing explains the
scripted starting casualties and resurrection; the dark-archers briefing names
Reveal this sector and its ten-second duration. The mission result retains all
eight existing score counters, including zeros, and adds separate successful
conversion and resurrection counts. Resurrection includes both priest
resurrection and the zombies/skeletons created by a necromancer's Raise the dead;
it counts successful units, not cast attempts or the original corpse types.
Converted passengers count once, same-seat
conversion does not, and mission-journal replay reconstructs the counters. These
bounded per-seat/type counters do not alter the eight-value multiplayer score
protocol or count conversion as recruitment or killing.

## A first match

### Local playtest repairs, 30 November 2026

Ctrl+O chooses a difficulty for the newly added computer. Before battle the
host can select a computer in Users and use Ctrl+Shift+D (Difficulty level).
Levels are stored in authenticated table options by stable bot identity and
survive removal of another bot, new matches and referee handover. Historical
table-wide difficulty remains the fallback for older tables. This changes only
Power Empires; other games keep their existing computer controls.

Single selections announce the unit or building directly. Groups announce
their types; mixed groups also give each type's count. Recruitment and research
choices show their price, and browsing buildings reports current research.
Visible objects use the same per-owner/per-type numbers as owned units rather
than internal entity IDs. A worker resumes construction of an unfinished gate;
entering a finished building is labelled separately from boarding a vehicle.

Combat notices distinguish ranged weapons, melee and simultaneous mixed hits.
They coalesce by sector, expire after eight simulation seconds and are spaced
three simulation seconds apart. Player input defers automatic speech; background
frames discard the pending speech while retaining alert history. RTS effects
are reduced to 20% for two wall-clock seconds during a notice, through the
existing sound-output gate. Input and the simulation continue normally.

Event history has four channels in order: All, Economy, Combat, Alerts.
Ctrl+- / Ctrl+= browse entries; adding Shift cycles channels without moving
the map cursor or changing the army selection. These are the main keyboard
minus/equal keys. F5/F6 retain Elten's volume controls, including on the map.
Each channel remembers its reading position. Browsing an event still points
the map cursor to its sector, except for capitulation. Changing the history
channel does not filter automatic warnings. The battle menu exposes the same
channels and browsing actions.

Economy includes construction, completed recruits, research and failed queued
orders/launches. Completed recruits remain browseable without adding speech
for every recruit. Combat includes attacks, building losses and capitulation;
Alerts includes depleted deposits, building losses and capitulation. The All
channel records each event once even if it belongs to two other channels.
Unit deaths are still excluded from this announcement history.

History retains 128 entries in All and 64 independently in each other channel.
Speech retains up to 16 pending entries with its existing expiry/priority.
Duplicate received events are bounded separately. Attack speech throttling
must not suppress distinct research/build completions in the history: the
PM4 replay exposed two different researches 13 ticks apart in one sector.

Public capitulation notices identify the participant. If capitulation ends the
battle, the confirmed result and final map readout include it as the victory
reason. Economic defeat is recorded separately from capitulation.

The reported two-second upgrade stall was not reproduced by replaying the
complete recorded match or by opening/playing the completion sounds in the
native host. FrameDiagnostics retains at most 64 slow stage/gap records and
saves power_empires_diagnostics.json in the existing program data directory when a
table battle closes. It records no account names or army contents. This is
diagnostic coverage, not evidence that the intermittent stall is fixed.

The player starts at their settlement. The first spoken line identifies the
location, available workers and current goal. Arrows explore neighbouring
sectors without moving troops. B describes the sector. E selects a worker, Tab points at a deposit,
and Backspace orders that worker to gather. W selects a building. Press A or Shift+A to browse its
orders and Enter to give the selected order. Space locates your selection; selecting alone does not
move the listener. Alt+M switches between the map and the last table field, where Tab moves through chat, history and people as usual.

F1 uses the standard Power Games keyboard-help document, including the return
to the map when reading help from chat. Ctrl+F1 opens the shared rules picker:
rules with a navigable contents list, in-game shortcuts, and current table
options. Help retains map focus and lets the game timer continue, including
in the solo campaign. F2/F3 and Shift+F2/F3 retain Power Games volume and sound
group controls; F4 remains Elten's feed action. Alt+F3 reads elapsed battle
time. F7 focuses chat; F11 reads player names without moving focus. Observers
use the same help, table toggle and clock shortcuts.
On the map Ctrl+J belongs to catapult selection. The invitation shortcut is
disabled in both the form handler and the native global context accelerators;
F1 omits that invitation binding. Invitations remain available through the
context-menu item, and Ctrl+J returns to its normal PG role in chat/table fields.

Select workers, choose timber or gold and give the order once. They travel
to a deposit, work, return their load and repeat until interrupted or the
deposit is exhausted. A different group may already be building while the
player explores. A completed farm increases capacity; it does not generate
a consumable meal every tick. Different buildings can produce independently.
Choose one recruit or start continuous training. Training and research in the same building share
one queue. Cancelling the last order refunds that job and leaves earlier work alone. Continuous
production reserves housing and pays only as each cycle starts. It waits for supplies or a new farm;
stopping repetition lets an already paid recruit finish. A working facility plays its progress counts.
New units gather at the building's rally point without another command.

## What a complete release includes

- Skirmishes against bots, human multiplayer, mixed tables and alliances.
  A bot sees only its own/allied observations; it scouts, assigns workers,
  rebuilds supply, defends, counters visible threats and attacks with groups.
  Difficulty changes decision quality/cadence, not the opponent's hidden data.
- The twelve original campaign missions and the orc outpost use their own
  maps, starting forces, scripted events, restrictions and victory conditions.
  A player can save a mission in progress as well as unlock the next chapter.
  A saved mission belongs to that login; an audio replay is for listening, not
  for resuming play. The separate skirmish
  selector offers all 88 text maps and the packaged quarry, with descriptive
  titles. See [map provenance](../LICENSES/SOUNDRTS-MAPS.txt).
- Economy, construction, finite gold/wood, carrying/depositing, housing,
  upgrades, research, repair, rally points, scouting, fog, land/air/water,
  transports, siege and magic, alongside melee, ranged and cavalry units.
  Terrain, passages, elevation, range, cooldowns and formation movement matter.
  Base gold and timber costs and times follow the original technology tree.
  Map-specific changes, such as the quarry's stone, still take precedence.
  Use mirror starts or measured map asymmetry in competitive games.
- In standard skirmishes a player loses when their last qualifying building is
  destroyed; a remaining soldier is not a settlement. The last surviving side
  wins together. Simultaneous elimination is a draw. Map scripts can replace
  this condition. Brief opening, score/status on
  demand and a single final result for everyone, including observers.

## Controls and speech

Selecting several units announces how many units the player controls. Space
and selection inspection add the count of each unit type on request;
an individual unit retains its serial number. A spoken count must not rely on
punctuation to distinguish a group from an individual with that number.
Available single and continuous recruitment orders include the cost per recruit
and required housing when browsing with A, in the order menu and in mnemonic
choices. Use the same technology-plan prices as the costs/requirements reference,
including stone on maps that use it. Omit zero costs and prerequisite buildings
or research from available recruitment choices. Activity/status reports remain concise.

The [comparison of player controls](POWER_EMPIRES_PARITY.md#from-intent-to-action) covers selection, groups, orders, movement, sound and navigation. The **Keyboard shortcuts** chapter in the game's rules is the player reference in each interface language; F1 gives help at the map. Map commands never take over text entry in chat.

The same commands must be reachable from the playfield menu. Preview where
a command will go; never treat inspection as a move. Announce a material
change once: an attack on a settlement, a new shortage, an objective or a
result. Aggregate battle losses by sector and production completions by
building/type. A new attack is not allowed to queue behind dozens of reports.
Do not repeat “not enough food” each tick, speak every hit, or dump missed
audio when a player returns to the game. Keep details in history/on request.
Use the whole mod bank first; stock sound is an explicit, event-specific
fallback. The synthesizer reads interface text. Training, research and
upgrades announce each tenth with a spatial actor clip, without a separate
production click. The listener hears their own original actor two semitones
lower, allies using the same original actor four semitones lower, and other
players using the other actor one semitone lower. Changes affect playback
frequency only. They do not change game ticks, visibility or production.
Recordings preserve each voice's shift. Older recordings without this field
use the current own or other pitch. The retired production click is skipped.

## Aerial detection

Air transports and gunships detect dark archers within 7 metres of the
aircraft, using actual positions and the sector width. This applies to
visible contacts, targeting and sounds. Neither can reveal cave occupants,
even if friendly infantry can see into the cave. A transport still detects
submarines in its own sector and the four cardinal neighbours. Gunships
cannot detect submarines. The computer uses the last position of a friendly
unit hit by an unseen attacker to place its detector.

## Local map design

Tab includes both sides of low shores. On land without land passages,
the sector summary also gives the directions of any shores.
When adding units, the first list announces the prompt and the current type.
Tab then moves through count, health and owner. Delete removes the entire
selected row of placed units or buildings, including a barrier on a passage.
Ctrl+Z restores the whole row. Another deletion requires a new selection.
Starting positions, deposits and shores have no deletion target.

A new player starts with 20 gold and 18 timber. M opens Starting resources
for each player. Enter opens Resource deposits for the selected sector.
The optional starting preset adds one town hall and three workers to any
placed forces. To omit the preset, choose Starting sector, select the player
and choose Use only placed units and buildings.

Rivers, lakes, seas and oceans support
ships but no construction. Bridges carry land units and ships, fords carry
land units. Both crossings allow defensive towers and passage fortifications.
Switching to open water or a crossing removes meadows (undo with Ctrl+Z).
Existing incompatible deposits and armies stay editable and block playtesting
until corrected. The editor normalizes old project crossings on load. Shipped
scenarios retain their original passage masks.

A ship in a navigable bridge sector can stay there. Its physical attacks
can only reach ships and only ships can hit it with physical attacks, even
from adjacent sectors. Passenger attacks use the carrier's position. Splash
stays on the struck level. Spells and mage or necromancer attacks cross the
deck. Dark archer arrows are stopped before they can inflict magical damage.

Choose Map design at table creation to open a local editor. TablePreparation
returns without creating a room. Skirmish templates copy one deterministic
variant, the first eight starting sides at most and neutral forces. The
original map, scripts and campaign checkpoints are independent of the copy.
The first mission objective supported by the editor is reaching a sector.

Start at A1. Arrows browse all sectors, Enter edits, B reads, Tab and
Shift+Tab review objects. Space marks opposite corners, then clears the
area. M opens project actions and help. Each change saves under the current
account in power-empires-map-projects.json. Ctrl+S retries saving. Ctrl+Z
and Ctrl+Y move through up to 24 edits while the project remains open.

Tab and Shift+Tab include each numbered meadow with its direction. V reads
the selected meadow's offset from the sector centre, first horizontally and
then vertically, to the nearest tenth of a metre. Zero components are omitted.
Delete removes the selected meadow and leaves all remaining positions intact.
Such a sector stores its feature positions with deposits first. The next Tab
selects the successor. Another deletion requires an explicit selection.
Ctrl+Z restores the original layout. Escape on the grid asks before exiting,
with No selected by default. The sector summary only counts meadows. Enter shows the current value for each setting.
When editing an area, settings that vary across the selection say so.

The grave key opens exploration with nothing selected. Space toggles a whole
movement group. Tab goes to the full unit list, where Space changes one type.
A group is checked when all its types are selected. Tab again reaches Deselect
all, followed by the side selector. Enter on a list starts exploration with
the selected types. A second press of the grave key leaves exploration.
The cursor checks one edge at a time without advancing the simulation.
The slowest selected unit sets the indicated pace. Cave sectors permit land
movement only. Passage controls can place walls or gates on specific edges.
Use T to start a fresh copy as player one against bots or to try a mission.
Escape returns to the editor. Local trials do not publish multiplayer results.

Tab on an explicitly placed building reads the owner, passage, posts
in use and capacity, and garrison by type. Enter opens the building.
Move from sector preserves owner and health. Add to garrison creates
new soldiers. A change of owner includes the guards. Deleting the
building releases them. A group can be split to edit one building.

In a local skirmish project, press Enter on the objective sector, choose
Claim neutral armies, pick an army and set one condition. Off removes it.
The optional entry_claims list stores [neutral owner, sector] for first
entry or [neutral owner, sector, mode, value]. Zero is army 1, -1 is army 2.
A rule for an empty army or a missing target prevents testing.

* hold counts consecutive game seconds with a unit present and no other
  players there. Neutral units do not contest the point.
* power compares local combat strength with the remaining defenders of
  that army, including armed towers and their garrisons. The search order
  and this test use the same height adjustment. Uphill accuracy follows
  combat rules. Extra ballistic range scales estimated effectiveness by
  the ratio to flat range. Bow users fire from one level up on either gate.
* troops_count and troops_percent count defeats and conversions once per
  original soldier. buildings_count and buildings_percent require actual
  destruction. Percentages use initial map-wide totals including garrisons,
  rounded up. Progress is shared. The building mode tracks one stable key
  in this army even if a priest later converts the marked structure.

F9 lists the open points, conditions and progress. The earliest eligible
entrant still present wins. A landing from a transport or a flyover counts.
Initial placements, buildings, seeing the sector and receiving troops
already there do not count as entries. The surviving army transfers once
without priest mana or a kill. Simultaneous arrivals resolve by a separate
seeded draw among distinct seats. Run neutral_armies_test.rb,
conditional_claims_test.rb and project_garrison_test.rb for coverage.

Run test/games/power_empires/map_project_test.rb for templates, simulation
and accessibility by movement type. Run map_editor_native_test.rb in the same
directory for forms, controls, storage, focus, trial return and language changes.

## Siege and idle catapults

Use Tab to point at a visible enemy building, select Siege with A or Shift+A
and confirm with Enter. The referee moves field catapults to firing positions
within 16 metres in the same or an adjacent sector. They take 8 seconds of
game time to deploy and 4 to pack. Losing sight of the target suspends fire.
Only a shot under an explicit Siege order generates the defender's siege alert.
It names the building, the target sector and the firing sector.

Alt+J selects idle field catapults in the viewed sector. Ctrl+Alt+J searches
the entire map. Both skip orders in progress, including deployment and
packing, and exclude passengers and garrisons. J and Ctrl+J still select
available field catapults regardless of orders.

## Opening truce

Each skirmish starts with five seconds of preparation at the selected speed.
The host enables combat at tick 10, 20, 40 or 80 for 0.5×, 1×, 2× and 4×.
Players, bots and neutral armies share the same deadline. Movement, work,
production and positioning continue. Offensive spells, including conversion
and attacks from transports, are unavailable until the truce ends.
Journal 17 verifies this cutoff on handover. The campaign has no truce.

## Simulation and network

One authoritative simulation, shared by multiplayer, bots and campaign.
Fixed logical clock independent of speech and rendering. Index entities by
sector/owner and update indexes on movement/death. Route groups on shared
terrain, not a path search per soldier per display frame. Cache terrain routes
with a bound and invalidate on topology change; dynamic blockers are never
permanently cached. Schedule due work; avoid scanning the whole world per
unit. Present audible groups, not one mixer voice per soldier.

LiveSessions owns the table, confirmed seats/epochs, start and durable result.
Final results larger than one 64-character event use the shared atomic action
payload codec under `power_empires_result_data`. Replay accepts only complete, verified
fragments from the current referee; earlier short `power_empires_result` events remain
readable. Scores, draws, capitulation reasons and host changes use the same path.
Communications carries orders, acknowledgements and viewer-specific projections;
it doesn't run the simulation. Commands must survive retries without a duplicate
charge. Use authenticated sender/seat, authority generation and per-seat command
sequence. Never send a complete enemy world to a client and rely on the UI to
hide it. Observers don't acquire a player's orders. After the whole team loses
an elimination skirmish, its defeated players can inspect the remaining battle;
before that they retain ordinary allied vision. The authoritative map loss
produces one defeat notice in All, Combat and Alerts, without ending other
players' battle. A campaign's empty roster is not assumed to be a loss. Reconnect
needs an acknowledged baseline before replaceable deltas; newest-only packets
must not drop unique fragments. Publishing a new host alone does not transfer
the world. Use an explicitly acknowledged handover or pause without fabricating
a winner. Never use the publicly readable table log for a private recovery image.

## Fleet and fire playtest rules (December 2026)

This is the agreed experimental balance revision, not a claim that competitive
balance has been established. Keep the official PowerGames application identity
and release 278 when deploying the local Power Empires integration. The imported
map and sound assets remain unchanged. Authored technology additions are in
`fleet_rules.rb`; model state is authoritative and reconstructed from orders.

### Research and equipment

Research can be paused in any research facility. Its paid cost and remaining
simulation ticks survive the pause. Training can run while research is paused;
manual resume finishes an active recruit first, then resumes the saved project.
Incomplete research gives no benefit. Cancellation retains the existing full
refund rule for research; destruction/capture loses unfinished work.

Water equipment is researched at a shipyard; air equipment at a workshop.
Completed equipment research applies to newly created eligible vehicles without
increasing production price. Existing vehicles retain their equipment until
retrofitted at an owned, completed, reachable facility. A group command skips
ineligible/already equipped units. Identity and unit number are preserved.
Two workplaces are available per facility: production/research reserves one;
otherwise both can retrofit. A working retrofit disables movement, the vehicle's
weapon and passenger attacks. Waiting or travelling is not working time.
Payment is taken when work starts. Cancellation refunds the unfinished fraction,
rounded down, and releases the unit. Destroying/capturing a unit grants no refund.

| Research | Facility | Gold / timber | Seconds | Prerequisite | Decision |
|---|---|---:|---:|---|---|
| Incendiary arrows | forge | 12 / 15 | 120 | shafts | agreed |
| Reinforced hulls | shipyard | 30 / 50 | 150 | forge | agreed |
| Ship fire protection | shipyard | 20 / 30 | 120 | forge | provisional |
| Ship firing positions | shipyard | 15 / 20 | 90 | mill | provisional |
| Reinforced air transports | workshop | 30 / 50 | 150 | forge | provisional |
| Air transport fire protection | workshop | 20 / 30 | 120 | forge | provisional |
| Air transport firing positions | workshop | 15 / 20 | 90 | mill | provisional |

Agreed water hull health/armour: boat 45/1, destroyer 60/2, battleship 60/2,
submarine 55/2. Their old-unit hull refits cost 3/3/10, 6/2/15, 8/5/30, 6/2/15
(gold/timber/seconds). Air hull 45/1 and 3/3/10 refit are provisional. Fireproofing
refit 3/5/10 and firing-position refit 3/4/10 are also provisional, not approved
design decisions. Applying equipment preserves damage and cannot heal twice.

### Crew, accuracy and spells

Boats and air transports retain eight transport places. Without firing-position
equipment passengers do not fight. Equipment supplies two positions for archers,
dark archers, skeleton archers, mages and necromancers. Infantry and engines must
unload. Initial crew uses loading order; manual changes take 12 ticks, during
which only the changed position is unavailable. Repeated commands do not bypass
this delay. One mode command cycles default, archers, mixed, magic, default.
Mixed seeks one of each category and falls back when a category is absent.
A group receives one announced mode, anchored to its lowest unit number (kind
and entity ID resolve equal per-kind numbers).

Meteors and Deadly fog appear as vehicle orders. A capable passenger with enough
unreserved mana is chosen, favouring an already seated caster. The spell reserves
mana, changes a position if necessary, approaches range without chasing enemies,
then spends mana on the attempt. Cancellation before attempting releases the
reservation. Regular magical attacks remain free. Casting leaves the persistent
mode unchanged; an archer-only mode replaces the caster afterwards. Raising the
dead requires unloading. Necromancers and mages have equal crew eligibility.

Air passenger accuracy is multiplied by 0.5. Incoming ranged attempts directed
at the vehicle, including misses and armour-blocked arrows, accumulate in twelve
250 ms buckets. Arrows weigh 1, ordinary mage/necromancer attacks weigh 4; the
provisional weight for other ranged weapons is 4. Up to 24 weighted attempts
in three seconds cause no penalty, and 72 cause the maximum relative 30% penalty.
This corresponds to 12 and 36 ordinary archers firing every 1.5 seconds. The
penalty applies to the vehicle's weapon and its active passengers. Terrain and
height still apply. The selected vehicle reports "Risk of missing" for the
platform factor; this is not a guarantee about a particular terrain-covered target.

An active offensive transport spell succeeds with 80% probability and then takes
an independent accuracy test. A successful inaccurate spell scatters 6–12 metres;
an off-map scatter is spent without an effect. Ground casting keeps its previous
rules. Defensive spell approach retains the task during retreat and retries only
after a known reduction in threat, not after a timer. Provisional threat tuning:
visible compatible weapons in neighbouring sectors, six seconds of net damage
versus current health; retry when original danger drops to 70% or less. No hidden
enemy state is consulted. This is scoped to transport spell approach, not a
general replacement of the game's combat AI.

### Damage, fire and fortifications

Physical arrows against all buildings, including walls, are multiplied by 0.2
before armour. Dark arrows split into 7 physical and 3 magic; shafts add 1.5 to
the physical component. Armour is subtracted once after combining surviving
components, preserving the existing minimum hit except for explicitly blocked
physical arrows. Upgraded water hulls block ordinary/reinforced physical arrows,
including guard-tower arrows. Dark magic, ship weapons and other suitable attacks
remain effective. Air hulls never get this immunity. Existing armour research
bonuses remain in the damage calculation.

Incendiary research affects current/future ordinary, dark and skeleton archers,
including eligible garrisons and deck positions; it excludes a tower's own weapon.
Only successful hits add heat. Soldiers do not receive burning damage. Each
target has one capped fire state, with thresholds 3/6/12 for highly susceptible
material. Fire falls one stage every three seconds after the last hit; protection
halves damage and reduces this interval to 1.5 seconds. Fire does fixed damage,
not a percentage of maximum health, and bypasses ordinary impact armour.

| Construction | Buildings | Thresholds | Damage per second by stage |
|---|---|---|---|
| Wood | hall, farm, mill, barracks, stables, workshop, watchpost, gate; orc equivalents | 3/6/12 | 2/4/8 |
| Mixed | keep, forge, crypt, shipyard, guard/cannon towers, reinforced gate | 6/12/24 | 1/2/4 |
| Resistant | castle, mage tower, temple, dragon lair | 12/24/48 | 0.5/1/2 |
| Nonflammable | earthwork, wall, reinforced wall | none | 0 |

Vehicle fire uses 3/6/12 and 0.5/1/2 damage per second. Assigning this same
susceptibility to all four water types, air transports, gunships and catapults
is provisional. Third-stage vehicle fire forces a panic retreat attempt and
interrupts work/firing until the fire falls below stage three. Vehicle-only panic
is a provisional scope: no ground soldier burning, involuntary disembarkation
or panic in occupied buildings has been added. Passengers retain the existing
loss-on-transport-destruction rule.

Workers build an earthwork first: 3 gold, no timber, 30 seconds, 200 health,
two garrison places. Empty earthworks admit every team; a completed occupied
earthwork admits its own team only. Occupancy, capture and completion invalidate
route caches immediately. Upgrading costs
4 gold/9 timber/60 seconds to reach the original 500-health/four-place wall;
the next stage preserves the reinforced wall's existing values. A completed
barrier retains its current access during upgrades. A finished wall blocks all
teams and requires a separately built gate. Enemy barriers can be attacked from
either face without granting passage to units behind them.

### Build 278 stabilization

Building upgrades can be paused separately from research. The cost and remaining
ticks survive; current-level recruitment runs during the pause. Resume finishes
the active recruit, holds subsequent paid recruits and completes the upgrade.
The production ledger and rally point survive changing building kind. Cancel,
capture and destruction clear paused/resuming jobs without double refunds.

Garrison commands distinguish soldiers taking guard duty from a building
receiving or dismissing its garrison. Browsing an owned building reports occupied
capacity. Accepted commands supply private semantic receipts, including the
resolved default action, so the view uses the same translated order labels.
Receipts remain valid on duplicate requests and do not enter the replay journal.

Visible low coastlines are selectable boundary landmarks on land and water.
Their default action chooses the correct side for each selected unit's medium.
Bulk loading orders eligible passengers by geometric distance, then unit number;
units that do not fit remaining capacity are skipped.

Sound frames filter distant non-alert events before enforcing their event budget,
using the listener already carried by the private sector query. Local movement
cues therefore survive unrelated remote mining traffic. No new audio assets are
required for this repair; subjective audibility still needs a listening session.

Combat warnings bypass the economy speech spacing and keyboard quiet period.
Losses of troops, vehicles and buildings share per-sector four-simulation-second
history windows (16 ticks): 8/4/2/1 real seconds at speeds 0.5/1/2/4. History is
updated immediately, including late network batches grouped by their event time.
Unspoken loss counts are separate from history and coalesce during a minimum
three-real-second speech interval. The pending queue is bounded to 16 sectors;
its eight-real-second expiry starts only after the grouping window is ready.
Background presentation clears pending speech, preserving history. Defeat
clears ordinary pending speech but retains other participant outcomes.
Other urgent speech retains its one-simulation-second spacing and two-second
expiry. Existing incident/sector windows already scale with simulation speed;
they must not be divided by speed again. Remote
alert requests precede map/roster pagination and preserve up to 128 notices,
instead of discarding all but twelve. Sustained attacks on one sector produce
one incident and at most one update to mixed combat; more than eight seconds
without attack attempts starts a new incident. Resource depletion is reported once per
owner/sector/material, at extraction of the last portion. Diagnostics retain
maximum delivery/speech tick ages without storing account names or message text.

### Observed-match repairs, 2 December 2026

The focused native grid owns the opening briefing, including the first focus;
its ordinary cell speech cannot immediately interrupt that briefing. History
stops at either boundary without repeating the current entry. Incoming ranged
or melee attempts start one incident even when every shot misses. Incoming
attacks belong to Combat and Alerts; outgoing combat belongs to Combat only.
Troop casualties join a one-second sector summary in history immediately and
wait up to that second for a combined spoken line. A destroyed transport names
the vehicle without enumerating its passengers. Ordinary player elimination is
public and distinct from capitulation.

A secured-sector report counts visible enemy units/buildings destroyed or
converted by the receiving player's team. It requires continued vision, a
friendly mobile unit in the sector and no perceived enemy there. Escaped units
and hidden passengers are not counted. Loss of vision discards the pending
count; empty-sector exploration does not announce a conquest.
The outcome is defended when allied troops or buildings held the sector without
detected enemies before combat; otherwise taking an enemy sector is secured.
Both wait for 60 simulation ticks (15 seconds) without combat touching either
end of cross-boundary fire. Ongoing hostile spell/ignition damage also postpones
the report. Dirty-sector presence snapshots avoid a full map scan each tick.
Three incoming attack starts within 240 ticks produce a harassment notice in
Combat and Alerts; a new start needs more than 32 ticks without incoming fire.
Changes in weapon class, misses and simultaneous attacks on allied owners do
not create additional starts. Further incoming attacks can remind after 120
ticks, while the three-start condition remains true. Harassment replaces the
repeated defended conclusion while that condition holds; quiet time alone
never creates a reminder. Counts and notice timing do not affect simulation
orders, damage, RNG or the journal format.

Recruitment descriptions include the paid active recruit and all waiting
recruits; only a mixed queue names the current type separately. Building upgrade
state is brief in browsing, with percentage on V. Available upgrades show their
actual price difference. Hull-aware health has an integer maximum. Dismissal of
a building's guard works independently of the inspected sector.

Locked plan descriptions put building/research prerequisites before resources;
available order prices remain compact. Forge construction requires a hall,
stables require a keep, and incendiary research requires shafts. Earthworks
require a hall, their wall upgrade requires a keep, and reinforced walls require
a castle. Gates have no prerequisite; reinforced gates require a hall. Completed
higher tiers satisfy lower-tier requirements. Presentation and authoritative
validation read the same tree, including the orc and quarry map layers.
Upgrading an earthwork to a wall asks for confirmation that passage will close
to friendly troops too, including repeated/group orders, before charging anything.
Manual firing-position assignment is one entry followed by a position/passenger
chooser (transport first for a group), with exact-recipient revalidation after
dialogs. Crew mode and deck spells stay in the primary order list.

Mobile carriers offer immediate disembarkation, disembarkation after travel and
one delivery followed by a return to the exact starting sector/point. All use
the existing authoritative command/replay path. Boats approach a reachable low
shore and land cargo on its landward edge. Partial disembarkation returns the
remaining cargo with the carrier and reports the space shortage once. Replacement
orders cancel the journey; queued deliveries remember their origin when they
start. Normal combat does not block the delivery/return leg. No automatic pickup
or repeated shuttle cycle is implied.

Air/water routing now uses shared bounded Dijkstra trees with integer axial and
diagonal lengths instead of treating both steps as equally long. Local movement
gets one opportunity in the existing sound budget after critical effects;
ordinary mining/combat noise cannot evict the only movement cue unnecessarily.
No weapon damage, hull strength, price or spell probability changed in this repair.

Validation records are kept in the workspace audit directory. The general
quality baseline predates existing build-278/local RTS changes; comparison with
the saved pre-repair sources shows no new quality findings. Do not mask that
older baseline debt by regenerating it from the current checkout. Native-control
and binary-language fixtures are automated checks, not a human listening test.

### Compatibility and validation limits

Campaign lessons 8 and 9 start with shafts and incendiary research, explicitly
approved after tests exposed their missing access to mills/forges. Their enemy
counts and parameters remain authored. Both briefings announce the research.
Campaign tests now conserve spell mana, assemble armies and coordinate assaults;
they do not spawn troops, edit health or invoke victory triggers.

The original fleet and fire playtest used `pg-rts-private-5` and format 4
journals. For the current revision and the older journals it can replay, see
[Current experimental build](#current-experimental-build). Multiplayer players
need the same revision; these changes do not delete saves, campaign unlocks or
audio recordings.

Regression coverage includes model combat/economy, the serialized private
protocol, native Elten A/Enter control delivery, paused-project and active-spell
replay, equipment capture, scatter probabilities, fire/panic, manual crew changes,
and the complete campaign. Fixed random seeds test reproducibility; they do not
establish competitive balance. Human listening and independent live-client
multiplayer acceptance must be distinguished from these automated checks.

## Verification and handoff

1. Test each rule on the shipping reducer. Finish missions/skirmishes, not just
   their first command. Include shortage, recovery, occupied destinations,
   inaccessible terrain, fog, paid orders, simultaneous outcomes and no-input time.
2. Compare fixed economic openings/counters and bot-only matches with swapped
   starts. Measure growing-army and long-match cost, median and p95 tick and
   input time on the same machine. Record unit counts and duration. A fast
   empty map or completing a match alone is not a performance result.
3. Use separate real ELTEN test accounts and private tables without notifications
   to outsiders. Test role-specific contents on the receiving client, not only
   at serialization. Exercise real orders, acknowledgements, spectator restrictions,
   rematch, return, host handover, final result, and cleanup. Include one match
   through the normal game field/menu and one larger battle. Don't control the
   desktop, change the system mixer, or interrupt the maintainer's game.
4. Record ordered speech and actual sound starts on muted *test outputs*;
   don't claim human listening, physical keyboard tests or independent links.
   Verify all five rulebooks/translation catalogs and the shipped audio inventory.
5. Only after the above: load the
   playable source into the available user copies. No signing, server schema
   change, GitHub push or public release is implied.

Upstream reference: [SoundRTS, pinned revision](https://github.com/soundmud/soundrts/tree/f3bd98384fb991e17b55e2f40bf31bf9e1f14989).
Its [README](https://github.com/soundmud/soundrts/blob/f3bd98384fb991e17b55e2f40bf31bf9e1f14989/README.txt)
separates the Python licence from the other materials. The local audio
preparation tool stages a hashed bank in ignored temporary storage. The 82
selected Opus files are included in Power Games; the maintainer confirmed
distribution permission on 2026-11-24 (see LICENSES/SOUNDRTS-AUDIO.txt).
