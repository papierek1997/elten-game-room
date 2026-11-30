# Sound RTS in Power Games

SoundRTS lives on the separate GitHub branch `soundrts`. It is available in
the lobby of that branch only. Synchronize shared changes **from** `main`;
never merge this branch into `main` or `deathmatch` to publish those changes.
The normal Power Games installer is built from `main`.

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

The player starts at their settlement. The first spoken line identifies the
location, available workers and current goal. Arrows explore neighbouring
sectors without moving troops. B describes the sector. E selects a worker, Tab points at a deposit,
and Backspace orders that worker to gather. W selects a building. Press A or Shift+A to browse its
orders and Enter to give the selected order. Space locates your selection; selecting alone does not
move the listener. F4 switches to the table, where Tab moves through chat, history and people as usual.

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
Communications carries orders, acknowledgements and viewer-specific projections;
it doesn't run the simulation. Commands must survive retries without a duplicate
charge. Use authenticated sender/seat, authority generation and per-seat command
sequence. Never send a complete enemy world to a client and rely on the UI to
hide it. Observers don't acquire a player's orders or hidden view. Reconnect
needs an acknowledged baseline before replaceable deltas; newest-only packets
must not drop unique fragments. Publishing a new host alone does not transfer
the world. Use an explicitly acknowledged handover or pause without fabricating
a winner. Never use the publicly readable table log for a private recovery image.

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
