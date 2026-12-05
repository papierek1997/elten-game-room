# Sound RTS in Power Games

SoundRTS lives on the separate GitHub branch `soundrts`. It is available in
the lobby of that branch only. Synchronize shared changes **from** `main`;
never merge this branch into `main` or `deathmatch` to publish those changes.
The normal Power Games installer is built from `main`.

## Current experimental build

This revision is based on Power Games 2.0.6.17, build 280. It adds per-bot
difficulty, event channels, clearer orders/production feedback, guarded
earthworks and shores, delivery-and-return orders, paused research/building
upgrades, and the fleet/fire rules described below. Keep all test participants
on the same revision; it uses private battle dialect 9, handover journal 8
and mission format 7. Handover journals 4–7 and mission formats 5–6 retain
their previous deposit/depot choices. Handover journals 4–6 and mission format
5 also retain the previous construction and automatic repair rules. Journals 4
and 5 also retain their original bot strategy.
It is a source-branch test build, not a new official Power Games release.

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
being spoken automatically. Combat progress reports count new results once a
minute; the closing sector report counts the whole engagement by unit type.
The standard no-settlement-building defeat rule is unchanged.
The general quality check uses the unchanged repository baseline. The
commander's scouting decisions use the same seeded shuffle in Ruby and
in ELTEN, including after a host handoff.

New normal and hard skirmish commanders can suspend military autorecruitment
to fund research or siege equipment without cancelling already paid recruits.
Visible fortifications encourage forge/workshop development and catapults.
An investment has a bounded saving period, and threats near home release the
reserve and the opening recruitment cap for defence. Economic decisions and
enemy estimates still use only the commander's own observed seat data; unit
prices, health, weapons and resource income are not increased for the computer.

For the current feature-by-feature comparison, including player controls and remaining differences, see [SoundRTS parity](SOUND_RTS_PARITY.md). Dated checkpoints below describe the build tested at the time.

This is the design and acceptance contract for the adaptation, not a list
of features already released. A standalone simulation, an asset inventory
or a working first mission is not a release candidate. Do not add a preview
entry to the public lobby or replace the maintainer's running copy to test it.

## Ordinary Power Games table, 24 November 2026

Skirmishes and the solo campaign are available from the normal table creator.
The current bank includes every recording from the soundpack, with stock effects and
original production counts where the mod has none. Two real accounts transferred a running battle
through the roster menu, continued playing and recorded one final result.
A second game covered the host leaving and returning to their army; a third
covered two changes of host with four active bots. Player selections and control
groups stay local. No army state or private orders are published to the table.
See [the comparison and test limits](SOUND_RTS_PARITY.md); the figures below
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

## A first match

### Local playtest repairs, 30 November 2026

Ctrl+O chooses a difficulty for the newly added computer. Before battle the
host can select a computer in Users and use Ctrl+Shift+D (Difficulty level).
Levels are stored in authenticated table options by stable bot identity and
survive removal of another bot, new matches and referee handover. Historical
table-wide difficulty remains the fallback for older tables. This changes only
SoundRTS; other games keep their existing computer controls.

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
reason; elimination rules themselves are unchanged.

The reported two-second upgrade stall was not reproduced by replaying the
complete recorded match or by opening/playing the completion sounds in the
native host. FrameDiagnostics retains at most 64 slow stage/gap records and
saves sound_rts_diagnostics.json in the existing program data directory when a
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

The [comparison of player controls](SOUND_RTS_PARITY.md#from-intent-to-action) covers selection, groups, orders, movement, sound and navigation. The **Keyboard shortcuts** chapter in the game's rules is the player reference in each interface language; F1 gives help at the map. Map commands never take over text entry in chat.

The same commands must be reachable from the playfield menu. Preview where
a command will go; never treat inspection as a move. Announce a material
change once: an attack on a settlement, a new shortage, an objective or a
result. Aggregate battle losses by sector and production completions by
building/type. A new attack is not allowed to queue behind dozens of reports.
Do not repeat “not enough food” each tick, speak every hit, or dump missed
audio when a player returns to the game. Keep details in history/on request.
Use the whole mod bank first; stock sound is an explicit, event-specific
fallback. The synthesizer reads interface text. Original actor clips mark production progress;
these are spatial game sounds, not repeated text announcements.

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
payload codec under `rts_result_data`. Replay accepts only complete, verified
fragments from the current referee; earlier short `rts_result` events remain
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
and release 278 when deploying the local Sound RTS integration. The imported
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
Background presentation and defeat clear pending speech, preserving history.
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

The private battle dialect is `pg-rts-private-5`, host handoff channel is
`pg-rts-handoff-4`, and deterministic mission/handoff journals are format 4.
Old simulation saves are rejected rather than silently replayed under different
combat rules. Files and campaign unlocks are not deleted. Audio recordings keep
their existing format. Multiplayer participants need the same revision.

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
