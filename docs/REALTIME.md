# Real-time games

Pong and Audio Ball have their own client lifecycle for physics and input.
They also use the shared `GameRoomSessionRunner` (`session_runner? true`) for
durable model events and tournament presence; `tournament_execution_kind`
identifies their separate real-time execution. The runner does not simulate
the ball or run a second real-time bot loop. `Channel` and `EventChannel`
share the Communications connection, queues, ping and delivery. The game
client is responsible for physics, resetting its own fields and transition
legality. LiveSessions stores the table, game start and durable outcomes.

A background-capable client may be created by an active covering UI before its
game view is visible again. `attach_view` must adopt the current UI thread for
the client's own coverage checks as well as attach its progress driver. Retain
the ongoing practice/game, not the old UI owner. Test both return-to-view input
presentation and suppression behind a different form; an isolated progress
driver test cannot prove the client's separate presentation gate is correct.
Regression: `test/games/mania_pisania/reattach_owner_native_test.rb`.

## Action path and authority

1. The active game field accepts fresh input; the engine validates the transition.
2. An accepted action goes straight to a bounded background send queue.
3. Communications broadcasts it to participants without an extra hop through
   the table host when the sender has authority to decide the outcome.
4. Before applying and presenting it, the recipient checks the authenticated
   sender, seat, match, generation, ordering and duplicates.
5. The table host reconciles the point with all required human participants.
   Only matching acknowledgements permit a point-presentation event. The score
   and game end are committed through the normal `action_for`, repository and
   replay path.

In Pong, a human player determines their own serve, hit and miss. The table
host runs the bots, including when observing; it does not take over human
paddles. Replaceable positions and snapshots have a separate path coordinated
by the table host. A remote observer reconstructs a full snapshot after checking
the sender and epoch; it does not try to replay from scratch a history of hits
that it never received. [Audio Ball](AUDIO_BALL.md) describes its own transitions
and the flight recipient's authority to determine the defense outcome.

Important actions require full delivery acknowledgement. A temporarily absent
recipient is not removed from the requirements. Positions may retain only the
latest value; actions must not be lost when packets are coalesced. Waiting for
the network or disk does not belong in the UI frame. A new game creates a new
client; old tasks, channel closures and repeated invitations must not disrupt
the new connection. Reconnect restores ping registration and channel settings
without requiring Enter.

Axel Pong prepares its reliable sender before an exchange with another player.
Successive returns wake the same native task rather than creating a thread on
the contact frame. It occupies at most one ordinary task slot in steady play,
releases it after 12 idle seconds or on close, and obeys the same delivery,
FIFO and reconnect rules. The sender does not drive physics or audio.
Regression: `test/games/axel_pong/rally_work_test.rb`.

Only a completed ordinary Pong hit is also sent on the fast position transport,
directly to the same peers. It is an extra copy, not a predicted bounce. The
receiver can present the next in-order hit once, with the usual seat and turn
checks; the matching reliable message must still arrive. If required delivery
is still unconfirmed after 32 ms, the existing channel tick may repeat the
datagram once to the same still-present required recipients. One early copy
within four positions of the next expected sequence may be held for 500 ms,
then offered only after every ordered predecessor is admitted. Losing every
fast copy leaves normal delivery intact. Arcade
rolls which change neither shield nor visibility do not occupy that ordered
lane. Goals, scores and other games do not take the fast path. See
`test/realtime/express_return_test.rb`.

For a flight between players on different clients, both engines use the
same baseline, X and full-precision speeds. Rounding a speed can move one
client across the lateral acceleration threshold. A local human/bot exchange
keeps its actual starting depth. Only the defender decides the outcome.
Do not predict another sideways step when the defender must already resolve
contact, or continue moving beyond the far end. Playing clients sound wall
contacts from their own simulation, not as reliable actions ahead of returns.
Observers still use the host's snapshots. After a point, an accepted serve
from the host supersedes the guest's estimate of the remaining countdown.
Regression: `test/games/axel_pong/remote_flight_test.rb`.

The last part of the predicted approach to another human is one-sided:
that player may already have decided the next action. Inside their final
contact unit, ease **only the outgoing depth** towards the baseline for
at most 12 extra simulation steps (192 ms). Keep a steady component: checking
that Y still changes is not enough if the sound is essentially stationary.
Compare gain over three steps as well as the actual mixer output on both
clients, including two consecutive delayed hits. This is not a playout buffer.
Apply the first authenticated reply immediately, keep the full incoming
flight and never synthesize a return. A longer outage still stops at the
line. Test both directions, including the return after a late message:
`test/games/axel_pong/remote_jitter_test.rb`.

Predecode only the rolling ball loop during audio setup. Rewind it once at
each accepted serve, return or shield hit without silencing a running voice
for a mixer buffer. Reapply the pan and level; a later snapshot must not
replay the same contact. At a remote reversal fade only the **error** in
predicted contact X over 48 ms. Never interpolate from an old position to a
moving ball: that delays the actual return and can point to the wrong side
of the paddle. Limit the residual error to half the current lateral distance.
For the rolling sound only, use a linear pan within one unit of the listener;
keep the existing curve outside that range. See `test/games/axel_pong/contact_audio_test.rb`
and `test/games/axel_pong/return_pan_test.rb`.

Axel Pong and Audio Ball each have an independent, local Ctrl+P setting
for replay recording. Both are off by default.
Keep the audio tap detached while disabled, including for observers.
Ctrl+Shift+S exports a recording; it must not start one. On opt-in during
a match, omit effects predating the switch. On opt-out release the active
capture without invalidating exports already in progress. Neither setting
affects playback of saved files.

Current session capacity is not a bound on historical account names. Invitation
retry/order metadata follows the current Power Games roster. Sequence watermarks
must instead survive departure and return within an epoch: a delayed authenticated
packet can still arrive after rejoining. Each lane remembers at most 256 account
names; a new 257th name requests the ordinary generation-safe reconnect before
admission. Do not prune replay authority on leave or replace name authorization
with an unproven current-native-participant-ID gate: the host can decrypt and ACK
a valid sender before its local participant list catches up. Preserve current
sender, match/epoch, sequence and delivery checks during recovery. Regression:
`test/realtime/channel_roster_history_test.rb`.

An addressed `send` or `send_event` takes `only: account`; a missing
recipient must never turn a private packet into a broadcast. Sound RTS uses
this for each seat's fog-limited observations and sounds. Its event dialect
opts into `membership_sequences: true`: a restarted sequence belongs to the
authenticated returning account only when the native member identity has
actually changed. The seat's independent order receipt and client
correlation still apply; a delayed reply cannot purchase a unit again.
Default Pong and Audio Ball dialects keep their original watermarks.
Regressions: `test/realtime/private_recipient_test.rb` and
`test/games/sound_rts/radio_test.rb`.

Sound RTS exposes late-join map access through the `spectator_view` table
choice, off by default. The shared table-variant presenter supplies the
widget and invitation labels. An admitted observer has no player seat or
order sequence. `watch` replies contain bounded sector pages and transient
effects; full-map and selected-player projections share the regular decoder.
Alt+F11 changes perspective without changing visibility or control of a player.
The host authorizes this separately from ordinary player queries, which cannot
use `watch` to bypass fog. An active seat may explicitly request an omniscient
sector projection only when the fixed roster contains exactly one human and
at least one server-controlled bot. The authority derives this permission
from its bot-seat configuration, never the request or spectator table flag.
Alt+F11 offers Player view / Full map in that training case. World visibility,
orders and AI remain unchanged; the setting is presentation-only and resets
on reconnection. A perspective generation rejects delayed responses
even after switching back to the same player. Audio uses independent bounded
buffers (64 listeners, 48 effects each), never another player's drained queue.
The table flag is part of the authority handoff identity; legacy journals with
viewing disabled retain their existing identity. Observer-host rendering uses
the same read-only projection as a guest. Regressions:
`spectator_protocol_test.rb`, `spectator_transport_test.rb`,
`spectator_native_test.rb`, and the shared `table_variant_labels_test.rb`.

Sound RTS keeps table departure and army surrender separate. Alt+F10 belongs
only to the active skirmish map and opens the ending picker; chat keeps its
ordinary shortcuts. A confirmed surrender uses the existing seat order for
hosts and guests alike, without leaving or aborting the table. The other
armies continue until the normal victory condition is met. Revalidate the
army after each modal, because simulation continues behind the picker.
Regression: `test/games/sound_rts/surrender_menu_native_test.rb` covers native
input, cancellation, guest surrender, observation and return to the same map.

Sound RTS handover journal version 6 stores human commands and a streaming
SHA-256 digest of computer commands. Recovery runs the same planners at the
same ticks and verifies their digest before resuming; it does not trust a
restored planner object. Versions 4 and 5 remain readable and select the old
planner; version 6 selects the development-aware skirmish planner. The 2 MiB transfer,
16,384 retained orders and bounded replay clock limits remain unchanged.
Ordinary computer movement no longer consumes the retained-order budget.
Regressions: `handover_test.rb` and `session_handover_test.rb`.

Sound RTS dialect `pg-rts-private-7` separates this simulation and roster
contract from earlier clients. Mission saves use format 5; older saves are
rejected rather than replayed under the changed boarding and AI rules.
Campaign progress is separate and is not reset.

Sound RTS private presentation preferences live in `sound_rts_presentation.json`.
F10's building-order grouping uses the shared native choice helper and atomic
Program JSON writes; it does not change table options or simulation state.
The saved choice applies to skirmishes and campaigns. Building-menu acceptance
rechecks the selected workers, sector and available order after the modal.

Sound RTS boarding reservations belong to the simulation, keyed by carrier
and passenger. Until physical arrival, passengers remain attackable in their
land sector. Capacity uses transport volume, not passenger count. Retasking,
death and capture release reservations. Owned roster pages include bounded
current/maximum mana, computed with regeneration; they reveal no enemy mana.
Remembered passages preserve their last observed barrier state. Regression
coverage is in `session_boarding_test.rb`, `session_feedback_native_test.rb`
and `session_reports_test.rb`.

Combat reports keep separate engagement totals and unreported counts. A
minute report drains only the latter; a final sector report uses the total.
Repeated-attack speech suppression cannot suppress these progress entries.
Ordinary economy speech expires after 12 simulation ticks (three seconds),
without removing history. Spell completions are grouped in history and do
not request speech. Buffer navigation does not change the map cursor.

Pong's Inferno difficulty adds `-inferno-1` to its existing event dialect,
including mixed and doubles matches. Earlier clients normalize an unknown
difficulty to Normal and cannot simulate this ball speed; their invitations
must not pass the channel gate. Levels 1–6 retain their existing dialects and
physics profiles. Custom and unlimited point targets keep their independent
`-targets-2` capability suffix.

## Pauses, timers and presentation

The timer uses the native `FormTimer` lifecycle with the match-cadence gate
described in [HOST_API.md](HOST_API.md). It does not catch up on missed frames.
A ready important action does not wait for the next periodic packet or frame.
While that timer drives Pong or Audio Ball on the active game form, the
common form timer must not pump the same channel, recorder and audio again.
Detached or not-yet-ready clients still get the ordinary fallback tick.
An optional room-activity hint uses only the current authenticated projection.
If a new chat line invalidates it, wait for the usual room reader; a contact
must not validate even a locally available stack on the playback frame.

Pong's serving-pair announcement is ordinary speech. The end of speech
synthesis is not a readiness barrier. After a point, the score schedule and
the usual 2.7 s preparation period apply; a late announcement does not start
another countdown. Network readiness is still required. Verification includes
a synthesizer that never returns the final index, as well as interrupted speech.

Automatic notices, including the serve warning, use `announce_progress` rather
than direct speech. This applies the shared background-speech preference and
keeps an enabled background notice from interrupting the foreground reader.
Suppressing presentation never cancels the warning deadline or queues speech
to be replayed on return.

Agreed point presentation may precede the durable write. It cannot change the
score by itself or repeat the effect after the later write. A connection pause
stops the game clock; replay does not treat an unconfirmed rally as a point.
Help and settings respect input blocking and key-release handling.

## P2P and measurements

Optional full P2P uses the native `p2p: :full` and
`p2p_participants_limit`. It is off by default; the limit is 8 participants,
and 0 means no limit. Observers count toward the limit; bot seats do not.
Without a direct connection, transport stays on the relay. Game Room does not
change ELTEN's global P2P consent. `routing: :peers` specifies recipients;
it does not prove that a physical direct connection exists.

Ctrl+F4 distinguishes HTTP, UDP to the relay and RTT for individual P2P
participants. The path state comes from `Session#p2p_status`, not the table
options. Expired RTT is not a current measurement; mixed connections require
separate descriptions. Reading the status does not send probes or start
connections or callbacks.

Measure HTTP, relay RTT, queues/UI, action application and durable writes
separately. Periodic diagnostics take a local snapshot and use one finite,
best-effort background write: the host logger can block on disk, so the frame
never waits for the report. Do not subtract raw clocks from different computers.
Scenarios should cover humans, bots, an observing table host, replacements, rematches,
background operation, reconnect, loss, duplication and reordering. Four
processes on one computer are not a substitute for different network links.
Regression tests are in `test/realtime/`, `test/games/axel_pong/` and
`test/games/audio_ball/`.
