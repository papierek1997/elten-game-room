# Power Empires

Power Empires is a real-time strategy game inspired by SoundRTS. The game ID
is `power_empires`; the model lives in `lib/power_empires/` and the Game Room
entry point in `games/power_empires.rb`. This document is the current
technical reference for its rules, controls, computer commanders, network
contracts, map editor, audio and verification. The player-facing controls
are in the game's rulebook (`tools/data/rulebooks/<LANG>/power_empires.json`); the
feature-by-feature comparison with SoundRTS and its acceptance evidence are in
[Power Empires: what a player can actually do](POWER_EMPIRES_PARITY.md).
Original maps and audio retain their [source credits](../THIRD_PARTY_NOTICES.md).

## Branch and distribution

Power Empires lives on the separate GitHub branch `soundrts` and is available
in that branch's lobby only. Synchronize shared changes **from** `main`; never
merge this branch into `main` or `deathmatch` to publish those changes. The
normal Power Games installer is built from `main`. The game keeps the
PowerGames application UUID. Do not add a preview entry to the public lobby or
replace the maintainer's running copy to test it.

A standalone simulation, an asset inventory or a working first mission is not
a release candidate. A complete release includes:

- Skirmishes against bots, human multiplayer, mixed tables and alliances.
  A bot sees only its own and allied observations; it scouts, assigns workers,
  rebuilds supply, defends, counters visible threats and attacks with groups.
  Difficulty changes decision quality and cadence, not access to hidden data.
- The twelve original campaign missions and the orc outpost with their own
  maps, starting forces, scripted events, restrictions and victory conditions.
- Economy, construction, finite gold and timber, carrying and depositing,
  housing, upgrades, research, repair, rally points, scouting, fog, land, air
  and water, transports, siege and magic, alongside melee, ranged and cavalry
  units. Terrain, passages, elevation, range, cooldowns and formation movement
  matter.
- A brief opening, score and status on demand and a single final result for
  everyone, including observers.

## Rules and mechanics

### Maps, seats and prices

The skirmish selector offers all 88 original text maps and the packaged quarry
map, with descriptive titles ([map provenance](../LICENSES/SOUNDRTS-MAPS.txt)).
An online table has at most eight playing seats, humans and bots combined.
Maps with more starting positions use the same limit in the creator and on the
host; neutral factions on the map remain. Base gold and timber costs and times
follow the original technology tree; map-specific changes, such as the
quarry's stone, take precedence. Use mirror starts or measured map asymmetry
in competitive games.

### Victory and defeat

In a standard skirmish a player loses when their last qualifying building is
destroyed; mobile units alone are not a settlement, but the last armed tower
counts as a surviving settlement. The last surviving side wins together.
Simultaneous elimination is a draw, also on maps with their own defeat
triggers. Maps with explicit defeat triggers retain
them. Campaign objectives are separate, and an empty campaign roster is not
assumed to be a loss.

Ordinary elimination matches distinguish a surviving field force, a last line
of armed buildings and an automatic economic defeat when neither recovery nor
combat is possible. The referee counts workers, funded recruits, available
housing, trainable units and resources recoverable by cancellation. The first
two changes appear in Alerts and All; the final cause also appears in the
defeat window or the match result. Simultaneous losses are evaluated together.
Economic defeat is recorded separately from capitulation. Speech never
controls simulation time.

### Time pressure

The optional `time_pressure` table setting (off, or 5 to 60 minutes) ends a
stalled skirmish in a draw. `TimePressure` counts real minutes at the table's
speed as simulation steps, so a successor reaches the same decision; the
chosen period is part of the handover header. Any exchange of fire, including
misses, any change of the score sheet (recruits, buildings, kills, losses and
deliveries) and any completed research starts the period again. A battle can
therefore not end during a fight. Every participant hears one warning a minute
before the draw. Players and computers are treated alike.

### Opening truce

Each skirmish starts with five seconds of preparation at the selected speed.
The host enables combat at tick 10, 20, 40 or 80 for 0.5×, 1×, 2× and 4×.
Players, bots and neutral armies share the same deadline. Movement, work,
production and positioning continue. Offensive spells, including conversion
and attacks from transports, are unavailable until the truce ends. The
handover journal header carries this tick. The campaign has no truce.

### Economy and gathering

Select workers, choose timber or gold and give the order once. They travel to
a deposit, work, return their load and repeat until interrupted or the deposit
is exhausted. A completed farm increases housing capacity; it does not
generate a consumable meal every tick. Different buildings produce
independently.

General gathering orders choose a live deposit of the requested material in
the target sector by its shortest available hauling route to a suitable
completed allied depot. Distance follows the land flow, including blocked
passages and wraparound exits, with local legs through passage centres; lane
offsets and movement speed do not affect the ranking. Equal distances use the
deposit's stable packed point ID, not its changing array index. Delivery
chooses a depot by the same distance, then by entity ID. Explicit resource
points remain binding until they run out, when the worker goes on with the
nearest point of the same material in the sector, and an extraction already underway finishes before
reconsideration. Without any depot, gathering collects and waits. Cached route
geometry and deposit choices are shared within a simulation step; an exhausted
cached node is reconsidered immediately for subsequent workers. These choices
do not use match RNG. A worker without an accessible depot keeps its cargo,
with a single warning naming the resource and collection area. Resource
depletion is reported once per owner, sector and material, at extraction of
the last portion.

### Construction

Building reserves materials when the order executes. A remote foundation
appears only when the first assigned worker enters its sector. Automatic
meadow choice minimizes squared distance from that arrival point, with the
packed point as a deterministic tie break. An explicit plot binds only the
order sent for it. A subsequent build or Alt+R uses automatic placement
unless the player indicates another meadow. Orders for passage defences
retain their exit, and watchtowers require no meadow.
Group and queued group orders share one project. Cancelling all assignments,
losing the last assigned worker or finding the site occupied refunds once. A
queued member retains a paid project while completing an earlier task.
Pending projects reserve IDs, not map objects, vision or prerequisites. A
worker resumes construction of an unfinished gate.

Locked plans list building and research prerequisites before resources;
available order prices stay compact. Forge construction requires a hall,
stables require a keep, and incendiary research requires shafts. Earthworks
require a hall, their wall upgrade requires a keep, and reinforced walls
require a castle. Gates have no prerequisite; reinforced gates require a hall.
Completed higher tiers satisfy lower-tier requirements. Presentation and
authoritative validation read the same tree, including the orc and quarry map
layers.

### Production, research and building upgrades

Choose one recruit or start continuous training. Training and research in the
same building share one queue. Cancelling the last order refunds that job and
leaves earlier work alone. Continuous production reserves housing and pays
only as each cycle starts; it waits for supplies or a new farm, and stopping
repetition lets an already paid recruit finish. New units gather at the
building's rally point without another command.

Research can be paused in any research facility. Its paid cost and remaining
ticks survive the pause, and training can run meanwhile; manual resume
finishes an active recruit first, then resumes the saved project. Incomplete
research gives no benefit. Cancellation refunds research in full; destruction
or capture loses unfinished work.

Building upgrades can be paused separately from research. The cost and
remaining ticks survive; current-level recruitment runs during the pause.
Resume finishes the active recruit, holds subsequent paid recruits and
completes the upgrade. The production ledger and rally point survive changing
building kind. Cancel, capture and destruction clear paused and resuming jobs
without double refunds. Recruitment blocked by an active upgrade names the
reason.

### Repairs

Automatic repairs rescue buildings below 30% health up to at least 50%,
sharing workers across emergencies, then finish ordinary repairs. A new
uncovered critical building can interrupt a rescue already above 30%.
Explicit single-target repair remains binding and waits when materials run
out. Local automation and Work here
stay local; Repair all keeps its own reachable-building scope. Per-worker
reviews are spaced by four simulation ticks, with shared site candidates and
stable assignments between reviews. Death, conversion, retasking and boarding
release assignments.

Nearby automatic repairs retain the interrupted gathering order, including a
specifically chosen deposit. Completion or disabling automatic repair
restores it only if the deposit, route and a suitable depot remain usable.
Already carried resources can still be delivered after depletion. A manual
replacement order discards the suspended job. The record is bounded to one
order per automatically repairing worker, with the same lifetime as its crew.

### Fortifications

Workers build an earthwork first: 3 gold, no timber, 30 seconds, 200 health,
two garrison places. Empty earthworks admit every team; a completed occupied
earthwork admits its own team only. Occupancy, capture and completion
invalidate route caches immediately. Upgrading costs 4 gold, 9 timber and 60
seconds to reach the 500-health, four-place wall; the next stage keeps the
reinforced wall's values. A completed barrier retains its current access
during upgrades. A finished wall blocks all teams and requires a separately
built gate. Enemy barriers can be attacked from either face without granting
passage to units behind them. Upgrading an earthwork to a wall asks for
confirmation that passage will close to friendly troops too, including
repeated and group orders, before charging anything.

A keep takes two attached towers and a castle four. Select the stronghold with
W, use A to choose an empty guard or cannon tower in its sector and press
Enter. Each attachment costs 2 gold and 2 timber. Once an idle worker reaches
the tower it takes 30 seconds for a guard tower or 40 for a cannon tower; two
workers halve this time. Work waits if no worker is free. The tower stops
shooting during the work and the stronghold can still recruit. Cancelling
forfeits the cost. The attached tower leaves the map and fires from the
stronghold, adding its health (retaining damage) and four posts.

An ordinary move under fire ignores unarmed empty buildings other than
barriers. Focus fire and attack moves keep their targeting rules.

### Runic circles and magic protection

A runic circle costs 30 gold and 10 timber, takes 120 seconds, requires a
temple and a meadow, and has 300 health with no armour. Construction also
requires an own mage or priest in its sector, outside transport or garrison;
their absence pauses work without losing materials or progress. A completed
circle has one post accepting only a mage or priest. The keeper neither
attacks, casts nor heals. The aura costs no ongoing mana, but exiting,
including escape from destruction, leaves the keeper at zero mana. Empty
circles provide no protection. A circle cannot burn or be converted; it does
not prevent conversion of other protected targets.

Occupied circles protect own and allied troops and buildings, including
themselves, within 12 metres. One to four overlapping sources give 25%, 45%,
57% and 65%; further sources add nothing. Active circles are indexed by sector
and damage queries cache their result for the current tick and target
position.

Protection from magic is researched in a temple for 50 gold in 120 seconds and
requires a mage tower. It gives priests a 100-mana spell protecting own and
allied troops within six metres for 20 game seconds. Its 50% reduction follows
those units and covers regular magic, the magical part of dark arrows and
damaging spells, but not physical damage or incendiary fire. The stronger of
the circle aura and the priest spell applies.

### Conversion

Conversion approaches to 12 metres, then channels for 6 game seconds plus 2
per housing place beyond the first (minimum weight one). An empty active
building takes 20 seconds, an abandoned one 10. Only empty targets are
eligible; runic circles are immune. The 150 mana is spent at channel start,
without refunds. Damage does not interrupt the channel; death, a new order,
lost target or ownership, or range does. Recognizing targets report every new
attempt, including same-tick retries, in Combat and Alerts. A successful
capture produces a normal loss notice without death effects or a kill score.
The captured troop withdraws to the priest if it can reach that sector; its former team ignores it for
automatic targeting for 2 game seconds. Explicit attacks and area damage
remain possible, and its own attack ends this grace period.

### Recall

Recall costs 150 mana and uses housing points (at least one per unit). Its
capacity is `max(12, floor(72 / (d + 1)))`, where `d` is the rounded-up
straight-line distance between sector centres, at least one: 36, 24, 18, 14
and 12 at one through five sectors. Candidates are ordered by distance to the
selected point, unit number and identity; those exceeding remaining capacity
are skipped. Loaded transports are excluded from area Recall. Pointing
directly at one own loaded transport costs 200 mana and moves that vehicle
with all cargo, without other units. Only a successful transfer spends mana.

### Raise the dead

Raise the dead accepts a destination from the map: a necromancer walks within
range of the bodies and casts without another confirmation. Travelling spends
no mana; cancellation and an expired or missing target do not charge the
spell. Raising the dead from a vehicle requires unloading.

### Surrender and abandoned armies

Surrender transfers surviving completed assets to a distinct neutral owner,
preserving participant and alliance identity. Buildings become inactive;
foundations, upgrades and production and research queues are discarded.
Building guards disembark, retrying once per game second if no landing space
exists. Vehicle passengers remain aboard. Abandoned troops defend only after
attack, while other armies ignore them unless explicitly ordered to attack.
Mobile assets quietly desert in five batches over five game minutes;
passengers leave with their carrier, with no corpses or combat scores.
Captured units leave this schedule and captured buildings resume normal
operation. Map-authored neutral armies, including those on JS11, are not
treated as abandoned. JS11 and SG2 require defeating them: a rival's surrender
and a rival's elimination both leave the battle running until the neutral
army is gone too, and only then name a winner (`World#neutral_stage?`,
`ScenarioEvents#neutral_objective?`). Table departure and army surrender are separate; see
[the realtime contract](REALTIME.md).

### Dragons

Select a dragon and use A or Shift+A to choose Fold wings or Spread wings.
Each change takes 3 seconds of game time, during which the dragon stands still
and cannot attack; stopping a transition leaves the previous movement mode in
effect. On foot it follows land passages, can enter caves and is vulnerable to
infantry. It needs land to touch down and permission to fly in the current
sector to take off. The dragon retains its identity, health and attack
cooldown. Taking off restores flight speed and damage. Folding wings does not
grant access to transports or garrisons. On foot every dragon keeps its armour
and health, moves at 1 m/s and deals half damage every 4 seconds at up to 4 m.

A young dragon occupies 3 population slots. It becomes an adult at 6 minutes
of game time, a great dragon at 15 and a legendary dragon at 60. A great
dragon needs a fourth slot and growth waits until it is free; the legendary
dragon still uses 4. An older dragon gets the first available slot, but
training reservations take precedence. Summoned dragons stay young. V reports
age; selection and V list the group from legendary to young. Growth appears in
Economy and a lack of room also in Alerts. Maturing preserves missing hit
points, the public number, current orders and attack cooldown. Conversion
preserves the birth tick and transfers the current population cost; Recall
uses the same weight.

| Stage | Minutes since hatching | HP | Armour | Damage | Range (m) | Flight (m/s) | Attack interval (s) | Slots |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Young | 0 | 30 | 0 | 4 | 4 | 1.75 | 4 | 3 |
| Adult | 6 | 40 | 0.5 | 4 | 5 | 2 | 3.5 | 3 |
| Great | 15 | 55 | 1 | 6 | 6 | 2.25 | 3 | 4 |
| Legendary | 60 | 70 | 1.5 | 7 | 7 | 2.5 | 2 | 4 |

In flight every dragon sees its own sector and up to eight neighbours. Great
dragons also see individual objects up to 18 m away and legendary dragons up
to 24 m. They detect dark archers and submarines within 7 m and 18 m
respectively, measured from the dragon to the target. Only legendary dragons
see inside caves from the air (telepathy); other flying units can locate caves
without seeing their contents. On foot all dragons have normal land sight
without detection. Sight and detection are shared by allies. The bonus radius
never removes sight of an adjacent sector on growth.

### Aircraft and destroyer detection

Air transports and gunships detect dark archers within 7 metres of the
aircraft, using actual positions and the sector width. This applies to visible
contacts, targeting and sounds. Neither can reveal cave occupants, even if
friendly infantry can see into the cave. A transport still detects submarines
in its own sector and the four cardinal neighbours; gunships cannot detect
submarines.

Destroyers reveal submarines to their team throughout their own sector.
Moving the last destroyer out of a sector removes that source of detection
immediately. A destroyer can spot a submarine beyond its weapon range in the
same sector, but needs another detector to engage one across the boundary.
Handover journals before version 25 and mission saves before format 12
retain the original detection rules.

### Siege

Use Tab to point at a visible enemy building, select Siege with A or Shift+A
and confirm with Enter. The referee moves field catapults to firing positions
within 16 metres in the same or an adjacent sector. They take 8 seconds of game
time to deploy and 4 to pack. Losing sight of the target suspends fire. Only a
shot under an explicit Siege order generates the defender's siege alert, which
names the building, the target sector and the firing sector.

### Closed roads and busy vehicles

Since journal 28 and mission format 15 (`OrderRules`) every march, patrol,
gathering, repair, construction and standing job ends when its road closes.
The owner hears one notice and the queue goes on. A vehicle being refitted or
preparing a deck spell refuses passengers, and a unit being upgraded does not
board. A caster walking to a fixed point keeps walking when the target sector
leaves sight. Changing crew positions, a rally point or research does not clear
queued orders. Earlier journals keep the rules they were recorded with.

### Search for the enemy

Search for the enemy is one authenticated group order for up to 256 troops. It
uses a shared observed chart, remembered resistance, a slowest-member pace and
melee, ranged and support ranks. Target effectiveness and health inform its
strength estimate. Losing groups withdraw along their trail; melee covers the
rear. Victory requires regrouping and an 8-game-second pause; retreat adds no
pause. An unchanged losing engagement is excluded until strength or observed
resistance improves. No safe route produces one Combat and Alerts notice and a
waiting group. A group that cannot meet is refused, and a member whose way to
the group closes, or a vehicle that starts taking passengers, leaves it. Exhausting reachable terrain ends the command; Behavior can
enable another circuit. Rank projections are shared per group and tick.

### Transports, boarding and delivery

After a team has explored both sides of a low shoreline, Tab and Shift+Tab
can select that shore from either sector even when neither is in sight.
Backspace sends ships to the water's edge and troops to the land side.
The host validates the pair against team exploration and terrain. Selecting
a remembered shore reveals no current contacts or landing conditions.

Boats and air transports have eight transport places. Boarding reservations
belong to the simulation; see [the realtime contract](REALTIME.md). Bulk
loading orders eligible passengers by geometric distance, then unit number;
units that do not fit the remaining capacity are skipped. Partial boarding
distinguishes accepted passengers from a full refusal.

Destroyers can inspect elevated shores in the next sector. This lookout
changes sight only. Range remains six metres, with the usual uphill and
cover penalties. Idle destroyers close on reachable targets along a shared
shoreline within their own sector. Hold prevents this movement. Focus fire
can target the same shore without requiring a water route onto land.

Submarines use three army housing places. They have twelve passenger places
for land units and no firing positions. From the land side of a known shore,
troops can board a boat or surfaced submarine in the adjoining water sector.
A catapult uses four places. A shipyard launches a submarine already diving.
Preplaced submarines start submerged. The Surface and Dive orders each take
eight ticks (two game seconds). During a transition the vessel remains visible
and can sail and fire. An immediate order changes depth without stopping the
vessel or clearing its queue. With Shift both orders can be queued, for
example sail, surface, unload and dive; the queue waits for the change to
finish. Stop cancels the current order and the whole queue. Only a fully surfaced submarine can board or unload.
It stays surfaced until ordered to dive. Boarding, unloading, delivery to the
destination and shuttle service lock diving. The existing transport orders
use the same shore point for a submarine, including an unload on the spot.

Only a fully surfaced submarine sunk within one metre of a valid boarding
point offers rescue. Each passenger gets an independent 50% chance to reach
a free landing spot. The world uses a separate seeded stream for these rolls.
The owner hears how many passengers reached the shore.
Handover versions through 24 and mission formats through 11 retain submarines
without transport or depth controls. Handover versions through 25 and mission
formats through 12 keep the one-place cost and old coast visibility and combat.

Mobile carriers offer local disembarkation, disembarkation after travel and
one delivery followed by a return to the exact starting sector and point. All
use the authoritative command and replay path. Boats approach a reachable low
shore within one metre of the boarding point and land cargo on its landward
edge. On a boat, surfaced submarine or air transport, each wave takes four
ticks (one game second), including the first after arrival. A wave uses up
to four transport places. Infantry land first, then other passengers, then
archers, with assigned deck shooters last. Within each group the first rider
who fits goes next. Deck fire still requires a ready firing position.
Fixed garrisons empty immediately. Mission formats through 13 and handover
versions through 26 retain the earlier landing rules.

Partial disembarkation returns the
remaining cargo with the carrier and reports the space shortage once.
Replacement orders cancel the journey; queued deliveries remember their origin
when they start. Normal combat does not block the delivery or return leg.

A resource shuttle (`:shuttle`, target `[sector, material]`,
`TransportShuttle`) needs workers aboard and repeats four legs: out (land the
crew at the deposit), dig (wait, exposed, until each worker has mined one
load and boarded; guards board last, after at most `GUARD_WAIT` ticks), home
(land the crew beside the nearest store of the material; boats use the
store land's closest low shore) and drop (workers deliver as usual and board
again). No town hall is needed at the deposit; shuttled loads carry a
`:shuttle` mark and earn no storage bonus. The cycle ends when the deposit
runs out, when no worker remains in the crew, or on any new vehicle order;
a crew member given another order, including stop, leaves the crew. A refused
order leaves the cycle running. The order accepts any deposit the team has
charted; the answer never depends on what lies in an unseen sector. A crew walks back to the shore when the store
lies inland. If the store falls, the load goes to another one; with none left
the player hears one notice and the cycle ends with the load kept. Every leg, boarding,
riding and the passenger count are part of the spoken unit line.
Computer players (since strategy 13) start one air-transport shuttle with up to
four workers once their home island has no gold to mine and they know gold
elsewhere (`CommanderShuttle`); its vehicle and crew are reserved from
airlift, scouting and detection.

Visible low coastlines are selectable boundary landmarks on land and water.
Their default action chooses the correct side for each selected unit's medium.
Boats load and land at a navigable bridge although it has no shore of its own;
submarines need a real shore. A ship in a navigable bridge sector can stay there. Its physical attacks can
only reach ships and only ships can hit it with physical attacks, even from
adjacent sectors. Passenger attacks use the carrier's position. Splash stays on
the struck level. Spells and mage or necromancer attacks cross the deck. Dark
archer arrows are stopped before they can inflict magical damage.

Air and water routing uses shared bounded Dijkstra trees with integer axial and
diagonal lengths.

### Fleet and fire

The fleet and fire rules are an experimental balance, not established
competitive balance. Authored technology additions are in
`lib/power_empires/fleet_rules.rb`; model state is authoritative and
reconstructed from orders.

Water equipment is researched at a shipyard and air equipment at a workshop.
Completed equipment research applies to newly created eligible vehicles
without increasing their price. Existing vehicles keep their equipment until
retrofitted at an owned, completed, reachable facility. A group command skips
ineligible and already equipped units; identity and unit number are preserved.
Each facility has two workplaces: production or research reserves one,
otherwise both can retrofit. A working retrofit disables movement, the
vehicle's weapon and passenger attacks; waiting or travelling is not working
time. Payment is taken when work starts. Cancellation refunds the unfinished
fraction, rounded down, and releases the unit; destroying or capturing a unit
grants no refund. Applying equipment preserves damage and cannot heal twice.

| Research | Facility | Gold / timber | Seconds | Prerequisite | Status |
|---|---|---:|---:|---|---|
| Incendiary arrows | forge | 12 / 15 | 120 | shafts | agreed |
| Reinforced hulls | shipyard | 30 / 50 | 150 | forge | agreed |
| Ship fire protection | shipyard | 20 / 30 | 120 | forge | provisional |
| Ship firing positions | shipyard | 15 / 20 | 90 | mill | provisional |
| Reinforced air transports | workshop | 30 / 50 | 150 | forge | provisional |
| Air transport fire protection | workshop | 20 / 30 | 120 | forge | provisional |
| Air transport firing positions | workshop | 15 / 20 | 90 | mill | provisional |

Agreed water hull health and armour: boat 45/1, destroyer 60/2, battleship
60/2, submarine 55/2. Their hull refits cost 3/3/10, 6/2/15, 8/5/30 and 6/2/15
(gold/timber/seconds). The air hull 45/1 with a 3/3/10 refit, the 3/5/10
fireproofing refit and the 3/4/10 firing-position refit are provisional.

#### Crew and deck spells

Without firing-position equipment passengers do not fight. The equipment
supplies two positions for archers, dark archers, skeleton archers, mages and
necromancers; infantry and engines must unload. Initial crew uses loading
order. Manual changes take 12 ticks, during which only the changed position is
unavailable; repeated commands do not bypass the delay. One mode command
cycles default, archers, mixed, magic, default. Mixed seeks one of each
category and falls back when a category is absent. A group receives one
announced mode, anchored to its lowest unit number (kind and entity ID resolve
equal per-kind numbers). Manual firing-position assignment is one entry
followed by a position and passenger chooser (transport first for a group),
with exact-recipient revalidation after dialogs. Crew mode and deck spells
stay in the primary order list.

Meteor shower and Blight appear as vehicle orders. A capable passenger with
enough unreserved mana is chosen, favouring an already seated caster. The
spell reserves mana, changes a position if necessary, approaches range without
chasing enemies, then spends mana on the attempt. Cancellation before the
attempt releases the reservation. Regular magical attacks remain free.
Casting leaves the persistent mode unchanged; an archer-only mode replaces the
caster afterwards. Necromancers and mages have equal crew eligibility.

#### Accuracy and spell scatter

Air passenger accuracy is multiplied by 0.5. Incoming ranged attempts directed
at the vehicle, including misses and armour-blocked arrows, accumulate in
twelve 250 ms buckets. Arrows weigh 1 and ordinary mage or necromancer attacks
weigh 4; the provisional weight for other ranged weapons is 4. Up to 24
weighted attempts in three seconds cause no penalty, and 72 cause the maximum
relative 30% penalty, corresponding to 12 and 36 ordinary archers firing every
1.5 seconds. Dragons are living units, not vehicles, and are exempt since
journal 28. The penalty applies to the vehicle's weapon and its active
passengers; terrain and height still apply. The selected vehicle reports
“Risk of missing” for this platform factor; it is not a guarantee about a
particular target.

An active offensive transport spell succeeds with 80% probability and then
takes an independent accuracy test. A successful inaccurate spell scatters
6–12 metres; an off-map scatter is spent without effect. Ground casting is
unaffected. Defensive spell approach keeps the task during retreat and retries
only after a known reduction in threat, not after a timer. Provisional
threat tuning: visible compatible weapons in neighbouring sectors, six
seconds of net damage versus current health; retry when the original danger
drops to 70% or less. No hidden enemy state is consulted. This applies only to
transport spell approach.

#### Damage and fire

Physical arrows against all buildings, including walls, are multiplied by 0.2
before armour. Dark arrows split into 7 physical and 3 magic; shafts add 1.5 to
the physical component. Armour is subtracted once after combining surviving
components, keeping the minimum hit except for explicitly blocked physical
arrows. Upgraded water hulls block ordinary and reinforced physical arrows,
including guard-tower arrows; dark magic, ship weapons and other suitable
attacks remain effective. Air hulls never get this immunity. Armour research
bonuses remain in the damage calculation.

Incendiary research affects current and future ordinary, dark and skeleton
archers, including eligible garrisons and deck positions; it excludes a
tower's own weapon. Only successful hits add heat. Soldiers do not receive
burning damage. Each target has one capped fire state. Fire falls one stage
every three seconds after the last hit; protection halves damage and reduces
this interval to 1.5 seconds. Fire does fixed damage, not a percentage of
maximum health, and bypasses ordinary impact armour. A fire announces its onset
once; higher intensity does not repeat it.

| Construction | Buildings | Thresholds | Damage per second by stage |
|---|---|---|---|
| Wood | hall, farm, mill, barracks, stables, workshop, watchpost, gate; orc equivalents | 3/6/12 | 2/4/8 |
| Mixed | keep, forge, crypt, shipyard, guard/cannon towers, reinforced gate | 6/12/24 | 1/2/4 |
| Resistant | castle, mage tower, temple, dragon lair | 12/24/48 | 0.5/1/2 |
| Nonflammable | earthwork, wall, reinforced wall | none | 0 |

Vehicle fire uses thresholds 3/6/12 and 0.5/1/2 damage per second; assigning
it to all four water types, air transports, gunships and catapults is
provisional. Third-stage vehicle fire forces a panic retreat attempt and
interrupts work and firing until the fire falls below stage three. Panic is
vehicle-only: there is no ground-soldier burning, involuntary disembarkation or
panic in occupied buildings. Passengers are lost when their transport is
destroyed, except for the submarine rescue rule described above.

## Controls and speech

The **Keyboard shortcuts** chapter of the rulebook is the player reference in
each interface language; F1 gives help at the map, and
[the comparison of player controls](POWER_EMPIRES_PARITY.md#from-intent-to-action)
covers selection, groups, orders, movement, sound and navigation. Map commands
never take over text entry in chat. Every command must also be reachable from
the playfield menu. Preview where a command will go; inspection never moves
troops.

### Map and first actions

The player starts at their settlement. The first spoken line identifies the
location, available workers and current goal; the opening sector introduction
also runs on the first active map update after silent table attachment, and the
focused native grid owns that briefing, including the first focus. Arrows
explore neighbouring sectors without moving troops. B describes the sector. E
selects a worker, Tab points at a deposit and Backspace orders that worker to
gather. W selects a building. A or Shift+A browses its orders and Enter gives
the selected order. Space locates the selection; selecting alone does not move
the listener. Alt+M switches between the map and the last table field.

Tab and Shift+Tab give the position of each visible unit or building within
its sector, using the same nine regions as the zoomed map, regardless of
heading. A group count or an object without a known position gets no
direction. Tab includes both sides of low shores, closed exits and visible
enemy building directions; on land without land passages the sector summary
also names shore directions. Tab reports damaged building health rounded down
to ten-percent bands, using “below 10%” for the lowest band; full-health
buildings stay concise. The optional ninth object-row item carries that band
to guests. W, Shift+W and the Fortifications list give the position of owned
buildings after the sector coordinates.

Arrow navigation remembers fixed land connections, including missing ones,
after sight is lost. A passage observed from either end updates cursor access
from both ends. Outside current sight, fortifications are memories, not fixed
geography, so a remembered wall, earthwork or gate does not permanently close
the cursor's route; actual troop movement uses current obstacles. Wrapped map
connections are carried explicitly through local and remote views: on two-row
JS10, a south exit must not also become a north wrap.

X reads timber, followed by stone when the economy includes it; the economy
menu uses the same order. A zero stock is reported even after a quarry becomes
a meadow. Gold and housing have separate shortcuts.

### Help and shared table keys

F1 uses the standard Power Games keyboard-help document, including the return
to the map when reading help from chat. Ctrl+F1 opens the shared rules picker:
rules with a navigable contents list, in-game shortcuts and current table
options. Help keeps map focus and the game timer continues, including in the
solo campaign. F2/F3 and Shift+F2/F3 keep Power Games volume and sound group
controls; F4 remains ELTEN's feed action and F5/F6 ELTEN's volume controls,
including on the map. Alt+F3 reads elapsed battle time. F7 focuses chat; F11
reads player names without moving focus. Observers use the same help, table
toggle and clock shortcuts. Alt+F10 on the active skirmish map opens the
ending picker.

On the map Ctrl+J selects catapults. The form withholds Ctrl+J from the Game
Room invitation shortcut through `game_room_invitation_shortcut?`, so neither
the form handler nor the native global context-menu accelerator accepts an
invitation there and F1 omits that binding. Invitations remain available
through the context-menu item, and Ctrl+J accepts them again in chat and other
table fields; see [invitation shortcut ownership](UI.md#invitation-shortcut-ownership).
J and Ctrl+J select available field catapults regardless of orders. Alt+J
selects idle field catapults in the viewed sector and Ctrl+Alt+J on the whole
map; both skip orders in progress, including deployment and packing, and
exclude passengers and garrisons.

### Selection and descriptions

Alt+P selects one vehicle type in the viewed sector or zoomed part of it.
Alt+Shift+P does the same across the map. The first press expands a single
vehicle's selection, and switching scope keeps the selected type when
available. Further presses in that scope cycle through populated types in
the same order as P. Neither shortcut moves the cursor or issues an order.
The semicolon still selects all local vehicles together, and Ctrl+P or
Ctrl+semicolon selects all vehicles across the map.

The first press of F, G, K, L or semicolon selects the whole family immediately.
Repeat the key within 700 ms of each previous tap to select one present type
at a time in the usual unit order. K selects legendary, great, adult and
young dragons in that order. After the last type or a longer pause, the next
tap selects the whole family again. Hold Ctrl for map-wide selection. The
timer uses real time at the keyboard, independent of the simulation speed.
Holding the letter does not advance the cycle. Alt+P and Alt+Shift+P have
no time limit.

Single selections announce the unit or building directly. Groups announce how
many units the player controls and their types; mixed groups also give each
type's count. Space and selection inspection add the count of each type on
request; an individual unit keeps its serial number. A spoken count must not
rely on punctuation to distinguish a group from an individual with that
number. Garrison occupancy precedes the sector in selection speech. Visible
objects use the same per-owner, per-type numbers as owned units rather than
internal entity IDs. Entering a finished building is labelled separately from
boarding a vehicle.

Recruitment and research choices state their price per recruit and required
housing when browsing with A, in the order menu and in mnemonic choices, using
the same technology-plan prices as the costs and requirements reference,
including stone on maps that use it. Zero costs and prerequisites are omitted
from available choices; blocked ones state prerequisites first. Browsing
buildings reports current research. Recruitment descriptions include the paid
active recruit and all waiting recruits; only a mixed queue names the current
type separately. Building upgrade state is brief in browsing, with the
percentage on V; V also reports research progress, including while paused.
Available upgrades show their actual price difference. Hull-aware health has
an integer maximum. Activity and status reports stay concise.

Garrison commands distinguish soldiers taking guard duty from a building
receiving or dismissing its garrison, and browsing an owned building reports
occupied capacity. Dismissal of a building's guard works independently of the
inspected sector. Accepted commands supply private semantic receipts,
including the resolved default action, so the view uses the same translated
order labels. Receipts remain valid on duplicate requests and do not enter the
replay journal.

### Worker orders and the building menu

A or Shift+A on selected workers opens Building: search by name, confirm once
or cancel with Escape. The first list contains unlocked, placeable plans even
without resources; native Tab opens the full catalogue. Both lists follow
development order. F10's Group building orders preference restores the flat
list; it is stored in `power_empires_presentation.json` and shared with the
campaign, not with other participants. Worker work orders follow Building
directly. Behavior groups automatic gathering, automatic repair and stance.
Attack-move, patrol, focus fire, block and hold are offered only to offensive
workers; soldiers in a mixed selection keep their own eligible orders.

### Fortifications menu

W/Shift+W includes one Fortifications entry with total occupied and capacity
posts; the mage tower remains outside this group. On that entry, A and Shift+A
cycle group manning, dismissal and eligible tower, gate and wall upgrades for
the viewed sector, and Enter executes the selected order. Tab switches to
manning or dismissing all posts across the map; each building uses troops in
its own sector. Enter without an order opens the list of earthworks, walls,
gates, defensive towers and runic circles, with each entry's occupancy and
location; there Tab shows watchtowers awaiting an upgrade. Each building
validates its own candidates and each tower pays for its own upgrade; check
the full cost and any shortfall before a group upgrade. Circles reserve their
eligible keepers before other posts take the remaining troops.

### Event history

Event history has four channels in order: All, Economy, Combat, Alerts.
Ctrl+- and Ctrl+= (main keyboard minus and equal) browse entries; adding Shift
cycles channels without moving the map cursor or changing the selection. Each
channel remembers its reading position and browsing stops at either boundary
without repeating the current entry. Browsing keeps the map cursor, the selection
and a chosen order. Changing the channel does not filter
automatic warnings. The battle menu exposes the same channels and actions.

Economy includes construction, completed recruits, research and failed queued
orders and launches; completed recruits stay browseable without speech for
every recruit. Incoming attacks belong to Combat and Alerts, outgoing combat
to Combat only. Combat also includes building losses and capitulation; Alerts
includes depleted deposits, building losses and capitulation. All records each
event once even if it belongs to two other channels. Individual unit deaths
are excluded from this history; casualties appear as sector summaries. History
keeps 128 entries in All and 64 independently in each other channel. Attack
speech throttling must not suppress distinct research or build completions in
the history. Duplicate received events are bounded separately.

Participant-fate entries are anchored once among the table's received native
history, so later chat does not appear before an old defeat. They create no
public chat or server event.

### Automatic speech

Campaign and table fields separate deliberate reads from automatic speech. All
automatic notices use native `speak(text, stop: false, break_sequence: false)`,
including first attacks, capitulation, elimination, own defeat and final
results; delayed network order receipts and automatic unit-following readouts
also queue. Deliberate keyboard reads keep native interrupting speech,
cancelling the synthesizer's pending texts without erasing their history
entries. No ELTEN or screen-reader code is changed. The ELTEN NVDA output has
no reliable utterance-end signal (`speaking?` returns false and a trailing
indexed `CustomCommand` can be skipped), so the game relies on native
plain-text queuing, not duration estimates, terminal markers, polling or a
host patch.

Before native submission, the bounded pending queue (16 entries) prioritizes
participant outcomes chronologically, then first-attack alerts, then ordinary
notices. Outcomes do not expire and own defeat does not erase other outcomes.
Battle completion drains remaining outcomes once before the result; pending
ordinary speech is discarded, with history retained. Covered or background
ingestion stays silent and background frames discard pending speech while
keeping history. Player input defers automatic speech.

The authority marks the first incoming attack per sector, and the next attack
after 240 simulation ticks without incoming attacks, with an optional sixth
notice element `true`; remote seats accept it only for incoming attacks.
Misses refresh that timestamp too. The flag changes selection before
submission and never interrupts already queued speech.

Ordinary economy notices have a lifetime of 12 simulation ticks (three game
seconds), checked before submission; older ones stay in history unspoken. A
text already handed to the native queue cannot be expired or reordered, so a
long read can delay it beyond that age, and the three-real-second loss spacing
is between submissions, not actual playback starts. No application-owned
speech worker or extra timer exists. RTS effects are reduced to 20% for two
wall-clock seconds during a notice, through the existing sound-output gate.

### Combat notices and losses

Combat notices distinguish ranged weapons, melee and simultaneous mixed hits.
Incoming ranged or melee attempts start one incident even when every shot
misses; more than eight seconds without attack attempts starts a new incident.
Sustained attacks on one sector produce one incident and at most one update
to mixed combat. Combat warnings bypass the economy speech spacing and the
keyboard quiet period; other urgent speech keeps its one-simulation-second
spacing and two-second expiry.

Losses of troops, vehicles and buildings share per-sector loss windows of four
simulation seconds (16 ticks): 8, 4, 2 and 1 real seconds at speeds 0.5, 1, 2
and 4. History is updated immediately, including late network batches grouped
by event time. Unspoken loss counts are separate from history and coalesce
during a minimum three-real-second speech interval. The pending loss queue is
bounded to 16 sectors; its eight-real-second expiry starts only after the
grouping window is ready. Incident and sector windows already scale with
simulation speed; do not divide them by speed again. A destroyed transport
names the vehicle without enumerating its passengers. Remote alert requests
precede map and roster pagination and keep up to 128 notices.

Combat progress reports list types and counts of newly neutralized enemies,
including buildings, once a minute; the closing sector report counts the whole
engagement by unit type. A secured-sector report counts visible enemy units
and buildings destroyed or converted by the receiving player's team. It
requires continued vision, a friendly mobile unit in the sector and no
perceived enemy there; escaped units and hidden passengers are not counted,
loss of vision discards the pending count, and empty-sector exploration
announces no conquest. The outcome is “defended” when allied troops or
buildings held the sector without detected enemies before combat; otherwise
it is “secured”. Both wait for 60 simulation ticks (15 seconds) without combat
touching either end of cross-boundary fire, and ongoing hostile spell or
ignition damage postpones the report. Killing passing enemies from an owned
sector without an incoming attack contributes to minute progress reports but
does not repeatedly announce that the sector was defended. Dirty-sector
presence snapshots avoid a full map scan each tick.

Three incoming attack starts within 240 ticks produce a harassment notice in
Combat and Alerts; a new start needs more than 32 ticks without incoming fire.
Changes of weapon class, misses and simultaneous attacks on allied owners do
not create extra starts. Further incoming attacks can remind after 120 ticks
while the condition holds, and harassment replaces the repeated defended
conclusion meanwhile; quiet time alone never creates a reminder. Counts and
notice timing do not affect orders, damage, RNG or the journal.

Notice diagnostics count delayed deliveries, merged entries, expired speech,
queue overflow and cooldown suppression separately and keep maximum delivery
and speech tick ages, without account names or message text.

### Capitulation, defeat and results

Public capitulation notices identify the participant. If capitulation ends the
battle, the confirmed result and final map readout include it as the victory
reason. Ordinary player elimination is public and distinct from capitulation;
public eliminations and capitulations appear once in table history. The
authoritative map loss produces one defeat notice in All, Combat and Alerts
without ending other players' battle.

A defeated participant receives a persistent native readout with Watch the
battle and Return to the table. The existing progress timer is reattached to
the dialog and then to its parent, so there is no second simulation clock.
Defeat is kept in the event buffer without a duplicate automatic reading. The
participant's identity and map visibility are unchanged. After defeat,
read-only army queries may address a chosen surviving ally; authenticated
authority checks reject a live participant, an enemy target and arbitrary
observers. Target changes invalidate old roster pages and producer details.
Without a living ally, only map browsing remains. After the whole team loses
an elimination skirmish, `World#update_eliminations` opens the geography of
the whole map to its players (terrain, shores, passages and deposit sites),
never other armies, their sounds or live deposit levels: an eliminated
friend must not relay a survivor's moves to another player by chat. The
table's spectator view setting is unrelated and only decides what newcomers
see. Regression: `elimination_native_test.rb` and `surrender_menu_native_test.rb`.

Results are persistent native multiline readouts whose initial automatic
announcement queues; deliberate refocus and navigation still interrupt. Table
foreground progress presents the result even while chat is selected, and the
common table presenter does not announce it a second time.

### Speech and sound principles

Announce a material change once: an attack on a settlement, a new shortage,
an objective or a result. Aggregate battle losses by sector and production
completions by building and type. A new attack must not queue behind dozens of
reports. Do not repeat “not enough food” each tick, speak every hit or dump
missed audio when a player returns to the game. Keep details in history or on
request.

## Computer commanders

Commanders use only their own seat's observed data: they never read hidden
enemy positions, and unit prices, health, weapons and resource income are not
increased for the computer. Difficulty sets the planning interval (easy 24,
normal 16, hard 10 simulation ticks; `Commander::INTERVAL`) and the decisions
below. New skirmishes use planner strategy 15; replayed journals select their
recorded strategy (see [Identifiers and formats](#identifiers-and-formats)).
Scripted campaigns keep their authored planner. These are deterministic
heuristics; fixed seeds test reproducibility, not a win-rate gain.

### Difficulty and scheduling

Ctrl+O chooses a difficulty for a newly added computer. Before battle the host
can select a computer in Users and use Ctrl+Shift+D (Difficulty level). Levels
are stored in authenticated table options by stable bot identity and survive
removal of another bot, new matches and referee handover; difficulty labels in
Users are refreshed from each bot's setting. All commanders start planning
together; when at least three computers play, subsequent planning is spread
over the normal interval. The seat list and seed determine the phases,
including after a handoff. Scouting decisions use the same seeded shuffle in
Ruby and in ELTEN.

A human gives every order through a menu, so a planning pass may issue only
a limited number of accepted orders: easy 6, normal 8, hard 10
(`Commander::ORDER_BUDGET`, enforced by `OrderBudget`). Orders of one kind
to the same target in a pass count once, as a human sends several workers to
one mine as a group. Further orders in that pass return `:busy` and are
planned again in the next pass; surrender is never held back, and scripted
campaign opponents are not limited. Unlimited passes peaked at 13-14 accepted
orders on every level in bot-against-bot matches on crossroads, highlands and
kel6.

Finishing a match (since planner strategy 13):

- A neutral guard more than twice as strong as the force is not an
  expedition goal (`pursuable?`); the army hunts the living opponent instead.
  Enemy memory records whether a player, not only neutrals, was seen there.
- With nothing armed nearby, targets are workers first, then buildings that
  provide survival, most damaged first, then other structures
  (`victim_rank`).
- Catapults (range 12 m against 6-7 m for towers) receive siege orders on
  the nearest visible enemy building they can drive to, armed buildings
  first; out of sight, they first drive beside it (`lay_sieges`). With a
  catapult in the army, a base held only by buildings counts as beatable.
- An idle air transport collects troops stranded on land without a known
  enemy (`collect_stranded`) and sets loaded troops down only beside an enemy
  the whole army can beat, otherwise on home ground (`landing_goal`). It is
  not sent hunting hidden attackers while troops wait for transport.

Neutral stronghold (`CommanderStronghold`, since planner strategy 13): once all
rivals are out on a map that still demands a neutral army, the commander
stops scouting and keeps armies and workers out of the camp's reach
(`safe_leg`), collects gold, and trains a dedicated force. Catapults clear the
ground units; gunships, one per dragon, follow against the flyers. Each wave
musters three sectors from the camp with an ordinary move, which spreads it
over the square, and attacks when everybody has arrived. A force stacked on
one point loses to the dragons' area fire.
Town halls stay out of reach of the camp and scouts keep looking for gold. SG2 is outside this plan: its
camps destroy both computers within two minutes.

Computer players carry gold from other islands one shuttle at a time, by air
or, since strategy 15, by boat (`start_boat_shuttle`): the crew walks to the
shore while the boat sails there. With gold known only across the water they
build a shipyard, which comes earlier than an air transport. The island layouts jl6 and jl7 therefore carry 25% more gold than the
original (`OriginalBoard::GOLD_PERCENT`). Most measured bot-against-bot
matches on them resolve; on jl7 an easy match can still stall when both sides
run out of gold without a boat.

Strategy 14 leaves a carrier alone until its last landing wave is ashore.
Strategy 15 boards an aircraft only when a beatable enemy is known. Otherwise
the empty aircraft explores and then waits at home. Sieges wait for the same
deadline as other advanced offensives, and a scout with no way home gives up
its place for 60 game seconds.

Strategy 15 also walks around a neutral camp of at least twenty soldiers while
a rival lives, wherever a detour is known (`mark_camp_zone`, `safe_leg`).
Matches may take longer; winning matters, not the clock. When a commander has
no gold left to earn and no enemy is near home, it releases its garrisons and
accepts an even fight. Measured on normal JS11, 8 of 16 seeds end within
30,000 ticks, against 4 before; on hard QC3 five of six end
instead of two. About one normal QC3 match in six still stalls when both sides
run out of gold and soldiers. The time pressure option ends such a battle.

### Economy and workers

Commanders recruit workers against observed reachable jobs, shortages,
hauling distance, idleness and housing reserves. Planning ceilings are
8/16/24 workers and 1/2/3 economic bases for easy/normal/hard, not free
population or starting assets. Two field workers stay reserved for the
economy and excess worker scouts are recalled after losses; buildings do not
count toward the second scout. Deposit assignments check the known hauling
route as well as the deposit, and workers avoid observed armed contacts near
that route. With a working mage tower, commanders assign workers to known,
reachable stone deposits and train stone golems at the normal price.

A worker's peaceful retreat ends on reaching safety when no known safe
resource job is available; a valid retreat already underway continues, but a
sheltered worker is not sent back and forth between neighbouring sectors.
Newly observed work resumes gathering; danger at the worker's own position
still triggers withdrawal. A local depot run in the home sector can proceed
despite nearby dragons only when the visible hauling area is outside fire and
splash range; enemy-held deposits and unsafe roads stay excluded.

Commanders check known routes and budget both repair crews through their next
planning turn. A small workforce reserves the price of a replacement worker
unless one is already funded. Housing shortages and a missing town hall take
priority over maintenance. Repairs prioritize buildings below 30% health
until they reach 50%. Workers reconsider danger and funding before
continuing, and can return to gathering.

### Development and investment

Commanders can suspend military autorecruitment to fund research or siege
equipment without cancelling paid recruits. Visible fortifications encourage
forge and workshop development and catapults. An investment has a bounded
saving period, and threats near home release the reserve and the opening
recruitment cap for defence. A hall is upgraded to a keep before waiting for a
siege workshop. Easy researches later.

### Scouting and claim points

Easy sends no dedicated scout; normal and hard reconnaissance starts after 60
and 30 game seconds. Persistent scout orders suppress combat during movement
and waiting, without preventing an enemy from attacking the scout. A lost scout
can be replaced from a gathering or waiting army, so stale intelligence cannot
freeze that army. On local projects scouts can seek public claim points and
wait on hold objectives. Field troops use observed opponents and known routes
after opening restrictions and home defence; thresholds must be met before a
claim point becomes an objective.

### Expeditions and tempo

First ground expeditions start no earlier than 240/120/45 game seconds for
easy/normal/hard. Advanced offensives are postponed until 8/6/4 game minutes;
heavy, magical, flying and naval combat units remain available for settlement
defence, and air landings wait for the same deadline.

Expeditions compare known unit types, durability, weapon rates and matchup
limitations, gather their force and retreat from an unfavourable fight. A
retry requires reinforcements or a newly observed reduction in the contact
that caused the retreat. Hard can stage two approaches over known roads and
leave healthy ranged units to cover wounded troops. Separate connected land
components keep newly landed troops independent of recruits on the home
island. The planner drops unreachable objectives and obsolete flanking
stages and ignores unrelated passing workers on its approach. A blocked
remembered passage is approached from its reachable side so its obstacle can
become a legal visible target. A locally observed attack target is kept while
detouring around a missing direct passage; losing sight keeps only its last
known sector, and re-observation, loss of a route or the operation's retreat
can end the engagement. A loaded air transport without an overseas objective
or unexplored frontier unloads on observed safe land, and an empty carrier
does not reload the same troops without a destination.

### Threat responses

Observed invisible enemies or unexplained damage make the commander pay for
detector transports and position them near threatened sectors, using the last
position of a friendly unit hit by an unseen attacker. Easy starts this
response after four game minutes. It cannot inspect hidden units and does not
change neutral map armies.

At least three armed flyers over a known deposit on the home land network
count as a blockade. During it the commander conserves materials for ranged
troops and uses temporary dragons before they expire. When pursuing dragon
summoning, it reserves up to four field mages for combat before assigning new
runic circle guards. When their exposed objective is visible and adjacent,
summoned dragons prioritise it over a stronger patrol to the side. Normal
opening delays still apply.

### Defence and magic

Defence construction uses observed threats near owned supply sites, spare
resources and bounded building targets. Easy and normal assign no ordinary
garrisons; hard fills available fortification slots and replaces casualties.
Workers and spellcasters needed for circles are not used as ordinary guards.
Stone-wall upgrades require a known alternative path around the closed exit.
All levels can develop runic circle prerequisites, prepare a keeper on an
available site, build and occupy circles; priests research and cast
Protection from magic through the ordinary paid commands.

## Campaign

The twelve original missions and the optional orc outpost can be finished
through player orders. A victory unlocks the next mission, including after
reopening the campaign; leaving early does not unlock a chapter. A player can
save a mission in progress; a saved mission belongs to that login. An audio
replay is for listening, not for resuming play.

New missions open a persistent native briefing before constructing the audio
bank, battle or realtime progress owner. Enter on Start mission begins play;
Escape returns to mission selection without advancing time or saving progress.
The acknowledged briefing is recorded once, without repeating it over live
combat; resuming a checkpoint keeps its resume introduction. Briefings state
the current objective before the narrative and F9 repeats it. The first
mission asks for a second farm and a barracks (one farm already exists). The
fallen-riders briefing explains the scripted starting casualties and
resurrection; the dark-archers briefing names Reveal this sector and its
ten-second duration. Lessons 8 and 9 start with shafts and incendiary research
so that mills and forges are reachable, and both briefings announce it; their
enemy counts and parameters stay authored. The campaign keeps its 130 infantry
and explains recalling them in batches.

After a mission, a focused native read-only text field keeps the outcome and
statistics. Tab reaches Close and Save battle replay, Shift+Tab returns to the
result and Escape closes it; saving a replay leaves the result open, and with
recording disabled the button is absent. The result keeps all eight score
counters, including zeros, and adds separate successful conversion and
resurrection counts. Resurrection counts successful priest resurrections and
zombies or skeletons created by Raise the dead, not cast attempts or corpse
types. Converted passengers count once and same-seat conversion does not.
Mission-journal replay reconstructs the counters. These per-seat, per-type
counters do not alter the eight-value multiplayer score protocol and do not
count conversion as recruitment or killing.

## Simulation, networking and protocol

### Simulation design

One authoritative simulation is shared by multiplayer, bots and campaign, on a
fixed logical clock independent of speech and rendering. Entities are indexed
by sector and owner, and indexes are updated on movement and death. Groups are
routed on shared terrain, not one path search per soldier per frame. Terrain
routes are cached with a bound and invalidated on topology change; dynamic
blockers are never permanently cached. Due work is scheduled instead of
scanning the whole world per unit. Audible groups are presented, not one mixer
voice per soldier.

`FrameDiagnostics` keeps at most 64 slow stage or gap records and saves
`power_empires_diagnostics.json` in the program data directory when a table
battle closes. It records no account names or army contents.

### Table, seats and results

LiveSessions owns the table, confirmed seats and epochs, start and durable
result. Final results larger than one 64-character event use the shared atomic
action payload codec under `power_empires_result_data`; replay accepts only
complete, verified fragments from the current referee. Scores, draws,
capitulation reasons and host changes use the same path. Communications
carries orders, acknowledgements and viewer-specific projections; it does not
run the simulation. Commands must survive retries without a duplicate charge,
using the authenticated sender and seat, authority generation and a per-seat
command sequence. Never send a complete enemy world to a client and rely on the
UI to hide it. Observers do not acquire a player's orders, and player
selections and control groups stay local. No army state or private orders are
published to the table.

A table freeze stops the simulation and both local and remote order entry.
On resume, preserve the unspent fraction of a tick, not time spent paused.
A refusal may consume an order number: only a baseline requested after
the refusal can establish the next number. A lost receipt, in contrast,
requires retrying the same order with the same number.

Reconnect needs an acknowledged baseline before replaceable deltas;
newest-only packets must not drop unique fragments. Publishing a new host
alone does not transfer the world: use an explicitly acknowledged handover or
pause without fabricating a winner. Never use the publicly readable table log
for a private recovery image. Late-join observer access, observer
perspectives, surrender, handover journals and boarding are specified in
[the realtime contract](REALTIME.md).

The remote navigation cache keeps only disclosed static geography, no live
army data, and clears on reconnection or a change of observation perspective.
Remote continuation pages keep fresh boundary observations. If visibility
changes between pages, discard the partial list and start from page zero.
An entity moving across a page boundary has one entry at its latest position.

### Identifiers and formats

All participants and spectators need the same revision. Raise the simulation
dialect whenever the content of its messages changes, so that different builds
do not join the same battle.

| Contract | Current value | Source |
| --- | --- | --- |
| Private simulation dialect | `pg-power-empires-private-18` | `Radio::DIALECT`, `lib/power_empires/radio.rb` |
| Referee handoff events | `pg-power-empires-handoff-5` | `lib/power_empires/table_handoff.rb` |
| Handover journal version written | 28 | `HostedMatch`, `lib/power_empires/hosted_match.rb` |
| Handover journal versions restored | 4–22, 24–28 | `HostedMatch#prepare_restore` |
| Mission save format written | 15 | `MissionJournal`, `lib/power_empires/mission_journal.rb` |
| Mission save formats loaded | 5–15 | `MissionJournal#load` |

From version 5 a handover journal stores human orders and a SHA-256 digest of
computer orders; from version 17 its header also carries the opening-truce
tick. Restore selects the planner strategy from the journal version. Version 28 uses
strategy 15, 27 strategy 14, 24–26 strategy 13, 22 strategy 12, 21 strategy 11, 19–20 strategy 10, 18 strategy 9,
15–17 strategy 8, 10–14 strategies 3–7, 6–9 strategy 2 and 4–5 strategy 1.
Earlier versions also switch off later rule sets through the `legacy_*` world
methods called in `prepare_restore`; mission formats do the same in
`MissionJournal#load`. During interactive restore, yield between complete
orders or ticks after about 12 ms or the batch limit, whichever comes first.

## Map editor

Choose Map design at table creation to open a local editor; TablePreparation
returns without creating a room. Skirmish templates copy one deterministic
variant, at most the first eight starting sides, and neutral forces; the
original map, scripts and campaign checkpoints are independent of the copy.
The first supported mission objective is reaching a sector.

Start at A1. Arrows browse all sectors, Enter edits, B reads, and Tab and
Shift+Tab review objects. Space marks opposite corners, then clears the area.
Enter shows the current value of each setting; when editing an area, settings
that vary across the selection say so. M opens project actions and help. Each
change saves under the current account in `power-empires-map-projects.json`;
Ctrl+S retries saving. A file that cannot be read is reported and never
replaced (`Storage`); the same holds for campaign progress and saved missions.
Only a missing file can start empty. The editor and campaign belong to one
login session, even if the next login uses the same account.
Ctrl+Z and Ctrl+Y move through up to 24 edits while the
project remains open. Escape on the grid asks before exiting, with No
selected by default.

### Objects, meadows and deposits

When adding units, the first list announces the prompt and current type; Tab
then moves through count, health and owner. Delete removes the entire selected
row of placed units or buildings, including a barrier on a passage, and Ctrl+Z
restores the whole row; another deletion requires a new selection. Starting
positions, deposits and shores have no deletion target.

Tab and Shift+Tab include each numbered meadow with its direction. V reads the
selected meadow's offset from the sector centre, horizontally then vertically,
to the nearest tenth of a metre, omitting zero components. Delete removes the
selected meadow and leaves the remaining positions intact; such a sector
stores its feature positions with deposits first. The next Tab selects the
successor, and another deletion requires an explicit selection. Ctrl+Z
restores the original layout. The sector summary only counts meadows.

In a new project each player starts with 20 gold and 18 timber; M opens
Starting resources for each player; Enter opens Resource deposits for
the selected sector. The optional starting preset adds one town hall and three
workers to any placed forces. To omit it, choose Starting sector, select the
player and choose Use only placed units and buildings.

### Terrain and crossings

Rivers, lakes, seas and oceans support ships but no construction. Bridges carry
land units and ships; fords carry land units. Both crossings allow defensive
towers and passage fortifications. Switching to open water or a crossing
removes meadows (undo with Ctrl+Z). Incompatible deposits and armies stay
editable and block playtesting until corrected. The editor normalizes project
crossings on load; shipped scenarios keep their original passage masks.
Passage controls can place walls or gates on specific edges. Cave sectors
permit land movement only. Check map offers optional land-route warnings for
resources, starts, claim points and a mission's destination, and warns about a
side without a settlement building and a destination that is already occupied;
they never prevent a test.

### Garrisons

Tab on an explicitly placed building reads the owner, passage, posts in use
and capacity, and garrison by type; Enter opens the building. Move from sector
preserves owner and health. Add to garrison creates new soldiers. A change of
owner includes the guards, and deleting the building releases them. A group
can be split to edit one building.

### Exploration and trials

The grave key opens exploration with nothing selected. Space toggles a whole
movement group. Tab goes to the full unit list, where Space changes one type; a
group is checked when all its types are selected. Tab again reaches Deselect
all, then the side selector. Enter on a list starts exploration with the
selected types, and a second press of the grave key leaves it. The cursor
checks one edge at a time without advancing the simulation; the slowest
selected unit sets the indicated pace. T starts a fresh copy as player one
against bots or tries a mission; Escape returns to the editor. Local trials do
not publish multiplayer results.

### Neutral army claims

In a local skirmish project, press Enter on the objective sector, choose Claim
neutral armies, pick an army and set one condition; Off removes it. The
optional `entry_claims` list stores `[neutral owner, sector]` for first entry
or `[neutral owner, sector, mode, value]`. Zero is army 1, -1 is army 2. A rule
for an empty army or a missing target prevents testing.

- `hold` counts consecutive game seconds with a unit present and no other
  players there. Neutral units do not contest the point. Hold timers include
  units present at setup.
- `power` compares local combat strength with the remaining defenders of that
  army, including armed towers and their garrisons. The search order and this
  test use the same height adjustment; uphill accuracy follows combat rules.
  Extra ballistic range scales estimated effectiveness by the ratio to flat
  range. Bow users fire from one level up on either gate.
- `troops_count` and `troops_percent` count defeats and conversions once per
  original soldier. `buildings_count` and `buildings_percent` require actual
  destruction. Percentages use initial map-wide totals including garrisons,
  rounded up. Progress is shared. The building mode tracks one stable key in
  this army even if a priest later converts the marked structure.

F9 lists the open points, conditions and progress. The earliest eligible
entrant still present wins. A landing from a transport or a flyover counts;
initial placements, buildings, seeing the sector and receiving troops already
there do not, so first-entry triggers still need an arrival. The surviving
army transfers once, without priest mana or a kill. Simultaneous arrivals
resolve by a separate seeded draw among distinct seats.

## Audio

Use the whole soundpack bank first; stock sound is an explicit, event-specific
fallback. The synthesizer reads interface text. Training, research and
upgrades announce each tenth with a spatial actor clip, without a separate
production click. The listener hears their own original actor two semitones
lower, allies using the same actor four semitones lower and other players
using the other actor one semitone lower. These shifts change playback
frequency only, not game ticks, visibility or production. Recordings preserve
each voice's shift; a recording without that field uses the current own or
other pitch. A working facility plays its progress counts.

The first volley of an outgoing engagement plays a four-note trumpet call
(`power_empires_6123`) for the attacker. The defender hears the 1.96-second
alarm (`power_empires_1078`). Incoming fire takes priority if both calls
coincide. A change of weapon during the same engagement updates the report
without repeating the outgoing call. Players watching another side hear that
side's signals. The full-map observer hears the incoming alarm. Both trumpet
sounds use the original soundpack recording. The new arrangement is kept
outside the upstream importer.

Air transports use flight recording B (`power_empires_1318`). Dragons in
flight and gunships still use both original flight recordings.

Sound frames filter distant non-alert events before enforcing their event
budget, using the listener carried by the private sector query, so local
movement cues survive unrelated remote mining traffic. Local movement gets one
opportunity in the sound budget after critical effects; ordinary mining and
combat noise cannot evict the only movement cue. Footsteps cannot displace a
settlement alarm when many sectors are active. Healing (1097) is heard once for every
further tenth of a unit's health. Sounds 1068 and 1093 are kept as supplied,
without an invented gameplay trigger.

Building ambience is scheduled by the bounded building-ambience mechanism and
follows the normal visibility, damage, effects-volume and enable gates.

| Asset | Building |
| --- | --- |
| `power_empires_6114` | Active runic circle (empty and unfinished circles are silent; releasing the keeper or leaving the audible neighbourhood closes the voice) |
| `power_empires_6115` | Orc pig farm (short, non-looping) |
| `power_empires_6116` | Human town hall (market ambience A) |
| `power_empires_6117` | Keep (gates with voices in the distance) |
| `power_empires_6118` | Castle (feast) |
| `power_empires_6119` | Human and orc barracks (muster) |
| `power_empires_6120` | Orc great hall (council) |
| `power_empires_6121` | Workshop (wheelwright's saw) |
| `power_empires_6122` | Human farm (feeding hens) |

These nine recordings are not from SoundRTS; their sources, edits and terms are
in [LICENSES/SOUNDRTS-AUDIO.txt](../LICENSES/SOUNDRTS-AUDIO.txt), and they are
excluded from the upstream-bank importer.

## Testing and verification

Model, native-control, translation, staged-package and replay tests live in
`test/games/power_empires/`. Notable groups:

- Computer commanders and replay: `commander_blockade_test.rb`,
  `original_maps_test.rb`, `neutral_stronghold_test.rb`,
  `strategy_replay_test.rb`, `handover_test.rb` and
  `session_handover_test.rb`.
- Speech: `automatic_speech_native_test.rb`, `campaign_result_native_test.rb`
  and `speech_priority_test.rb`, together with the alert, loss-window,
  remote-seat, battle and native field tests. Native tests capture actual host
  `speak` flags against a controlled speech output; they are not a listening
  test.
- Map editor: `map_project_test.rb` (templates, simulation and accessibility
  by movement type), `map_editor_native_test.rb` (forms, controls, storage,
  focus, trial return and language changes), `neutral_armies_test.rb`,
  `conditional_claims_test.rb` and `project_garrison_test.rb`.
- Fleet and fire: model combat and economy, the serialized private protocol,
  native A/Enter control delivery, paused-project and active-spell replay,
  equipment capture, scatter probabilities, fire and panic, manual crew
  changes and the complete campaign (`fleet_*_test.rb`, `campaign_test.rb`).
  Campaign tests conserve spell mana, assemble armies and coordinate assaults;
  they do not spawn troops, edit health or invoke victory triggers.
- Ctrl+J on the map: `map_invitation_native_test.rb`.

`tools/benchmark-power-empires.rb` measures tick and order times with growing
armies; see [Tools](TOOLS.md). Fixed random seeds test reproducibility; they do
not establish competitive balance. Distinguish automated checks from human
listening and independent live-client multiplayer acceptance.

Before handing over a change:

1. Test each rule on the shipping reducer. Finish missions and skirmishes, not
   just their first command. Include shortage, recovery, occupied destinations,
   inaccessible terrain, fog, paid orders, simultaneous outcomes and no-input
   time.
2. Compare fixed economic openings and counters and bot-only matches with
   swapped starts. Measure growing-army and long-match cost, median and p95
   tick and input time on the same machine, with unit counts and duration. A
   fast empty map or completing a match alone is not a performance result.
3. Use separate real ELTEN test accounts and private tables without
   notifications to outsiders. Test role-specific contents on the receiving
   client, not only at serialization. Exercise real orders, acknowledgements,
   spectator restrictions, rematch, return, host handover, final result and
   cleanup, with one match through the normal game field and menu and one
   larger battle. Do not control the desktop, change the system mixer or
   interrupt the maintainer's game.
4. Record ordered speech and actual sound starts on muted test outputs; do not
   claim human listening, physical keyboard tests or independent links. Verify
   all five rulebooks and translation catalogues and the shipped audio
   inventory.
5. Only after the above, load the playable source into the available user
   copies. No signing, server schema change, GitHub push or public release is
   implied.

Joint playtests should cover: bots with different difficulties, changing one
before the start; recruiting while research or an upgrade is paused, then
resuming; garrisoning an earthwork, crossing a shore, delivering troops and
returning with passengers who could not disembark, crew changes and spells on
board; a defended versus a captured sector and 15 seconds of peace, including
harassment from three separate attacks in a minute; the Building menu with
search, confirmation and Escape; and joining during a battle with and without
spectator viewing, surrendering without leaving the table and switching
permitted observer perspectives.

## Upstream SoundRTS provenance

Power Empires is derived from SoundRTS at the
[pinned revision](https://github.com/soundmud/soundrts/tree/f3bd98384fb991e17b55e2f40bf31bf9e1f14989).
Its [README](https://github.com/soundmud/soundrts/blob/f3bd98384fb991e17b55e2f40bf31bf9e1f14989/README.txt)
separates the Python licence from the other materials.

- Maps, campaigns and rule data: `tools/compile-power-empires-layouts.py`
  compiles the declarative upstream files and integer trigonometry tables into
  `lib/power_empires/original_layouts.rb` and `map_index.rb`; no upstream code
  runs in Power Games. See [map provenance](../LICENSES/SOUNDRTS-MAPS.txt).
- Audio: `tools/prepare-power-empires-audio.rb` stages a hashed bank from a
  clean checkout in ignored temporary storage. Power Games ships 214 effects
  from that bank (43 of the 47 soundpack recordings, original effects where
  the soundpack has no cue, and actor recordings for production counts,
  acknowledgements, completions and losses) plus the trumpet arrangement
  and nine additional recordings listed under [Audio](#audio). The maintainer's distribution
  permission for the SoundRTS recordings is recorded in
  [LICENSES/SOUNDRTS-AUDIO.txt](../LICENSES/SOUNDRTS-AUDIO.txt).
- Behaviour: code comments citing SoundRTS mark mechanics that follow the
  original (for example stereo panning, production-order queues and group
  retasking). Differences are listed in
  [the comparison](POWER_EMPIRES_PARITY.md#what-is-carried-over-and-where-this-adaptation-differs).
