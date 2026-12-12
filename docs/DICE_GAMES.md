# Dice games

Dice poker and Liar's dice use the ordinary LiveSessions game/action/replay path, shared
SessionRunner, bot coordinator, history, context help and sound output. No
separate scheduler or UI loop is introduced. Both support 2–8 seats.

## Dice poker

Five six-sided dice; choose two or three throws and 1–20 rounds.
The default is three throws, three rounds, sixes high, with straights,
1,000 chips per player and a 10-chip ante.
Hands descend: five equal, four equal, full house, straight, three equal,
two pairs, pair, high die. Compare repeated faces first, then kickers.
The two straights are 1–5 and 2–6; the latter is higher. Other table variants
omit straights or also make ones aces above sixes. No flush is possible.
An optional opener limit gives later seats at most the throws used by the
round's first player. The opener rotates. These are independent settings.

Sources:

- [GLD Products manual, page 16](https://s7d2.scene7.com/is/content/academy/10584905):
  three throws, retaining dice, sixes as aces, complete ranking with straights.
- [Dice Game Depot rules](https://www.dicegamedepot.com/poker-dice-rules/):
  no-straight variant and ones high.
- [Poker dice rule collection](https://officialpokerrules.com/poker-dice/):
  two-throw variant and alternative conventions.
- [Nordic Dice Games](https://nordicdicegames.com/games/poker-dice):
  the optional opener throw limit.

Dice poker always plays for chips and conceals rolls from other players'
ordinary views; there is no public-dice or point-scoring selector.
It collects ante from every seat (or their shorter all-in), then proceeds
directly to throws. The shared `start_auction(..., betting: false)` builds the
same contribution ledger but completes its opening stage without bids. The
only auction follows everyone's kept hand. Main/side pots follow covered contribution levels and
eligible hand ranks, with tied layers divided in seat order and uncalled excess
refunded. A sole contender wins immediately. Balances plus pot are conserved;
zero balance is permanent elimination only after settlement. The match ends at
the round limit or with one solvent seat. B/R enters a custom raise, C checks
or calls, F folds, A goes all-in. All rolls use native server dice, retaining
the selected values. The existing RollAndScore surface handles dice selection.
Enter rolls; 1–6 select values for reroll, Shift+1–6 keeps them, K stands,
Space reads the dice, S reads balances. H recalls only the viewer's own
hand, also while waiting and betting. No card-hand metadata is used.

Shared history and other viewers' live speech say only that the actor rolls
or keeps the hand. The owner receives the detailed roll through `describe_event`;
shared history never stores that private presentation. At contested settlement,
the remaining contenders' complete final hands appear before pot awards.
Folded hands and an uncontested winner are not revealed. This is presentation
privacy, **not protection against a modified client**: the existing native public
dice events still contain faces. No server-private protocol is claimed here.
Do not confuse this with Liar's dice's commitment protocol below.

Bots use their own dice, public throw limit, balances and eligible
pot layers, not completed opponents' hands. Unknown strength is approximated
using a bounded model of which dice a player would keep to improve the
percentile of the final hand. When the opener sets the throw limit, stopping
also limits the opponents' rolls in the evaluation. This is an estimate,
not knowledge of hidden decisions. Raises model matching
solvent opponents and cap exposure. Regression: `poker_hidden_test.rb` compares
action values, chosen actions and subsequent RNG state with opposite hidden
hands; pot tests retain independent probability and production-settlement
oracles. `default_hidden_test.rb` checks the single supported format and
ante-only all-in showdown. The reviewed `v2/dice_poker_hidden.json` model trace
covers complete rounds after retirement of the old point-only fixture.

## Liar's dice

Choose Classic (no wilds), Red Dead style (no wilds plus exact calls), or
Perudo (wild ones, half/double conversions). Start with 1–5 dice, default five.
The bid covers all cups. A successful bluff challenge removes the bidder's die;
otherwise the challenger loses one. In Red Dead style a successful exact call
removes one die from every opponent; a failed call removes the caller's die.

Perudo cannot ordinarily open on ones. Switch to ones with half the old count,
rounded up; switch back with double plus one. Optional Palifico lasts only the
round immediately following a first loss down to one die, with more than two
survivors. Ones stop being wild. Only players who have declared Palifico may
change the face, using normal numeric increases. Optional Calza can be called
by any living participant except the bidder before the next accepted bid. A
correct call recovers one die up to the initial limit; a wrong call loses one.

Sources:

- [Asmodee Perudo rulebook](https://cdn.svc.asmodee.net/production-asmodeees/uploads/2023/12/perudoclassic_es_rules_compressed.pdf):
  ordinary bids, wild ones, conversions, Palifico and optional Calza.
- [Rockstar game tips reproduced by iRedDead](https://www.ireddead.com/rdr/news/rdr-gaming-tips-be-unpredictable-in-liars-dice):
  the Red Dead Redemption minigame. The original Rockstar page was unavailable.
- [Red Dead walkthrough](https://gamefaqs.gamespot.com/xbox360/957922-red-dead-redemption/faqs/82257):
  corroborates the exact-call outcome.

An ordinary loss starts the next round with the loser, or the next surviving
seat if eliminated. A successful Red Dead exact caller starts next; a successful
Calza uses the last losing seat. There are no chips or copied commercial assets.
B opens the quantity/face form, K challenges, D calls exact, V reads one's own
cup, L reads the bid. The main list shows at most six minimum bids plus calls;
the bot's legal set retains every genuinely legal quantity/face pair.

## Private-roll protocol

1. Every living participant saves a 128-bit secret and nonce through the shared
   HiddenSubmissions vault and publishes its SHA-256 commitment bound to the
   round and seat, preserving authenticated participant replacement and archive
   restore to another table. Vault access remains scoped to the live session.
2. Only after every commitment is accepted, the ordinary elected executor
   publishes one native server seed for that exact round.
3. A domain-separated SHA-256 stream combines that seed with each private
   secret. Rejection of bytes 252–255 maps independent bytes to faces 1–6
   without modulo bias. The public seed alone does not disclose a cup, and
   a participant cannot select its secret after seeing that seed.
4. A challenge fixes the bid and caller. Participants reveal secrets/nonces;
   replay checks the prior commitments, regenerates dice and settles only
   after all living cups are authenticated. Verified receipts drive the
   existing owned-vault cleanup. Retries retain the original envelope.

Commit/reveal values fit the existing 64-byte dialect. Private phase actions
share one executor and are concurrent only inside the same phase and round.
Guest executors disclose only their own secret; a host can control its bots.
Host handover and saving are blocked while secrets are pending. Replacing a
person is blocked only for that person's pending secret. No game-specific
invitation, transfer bypass, transport, polling or global keyboard patch exists.
Use the same profile to retain a pending secret; the model reports missing
data and storage failures. Public replay never stores private values before
the challenge. UI and bot views are separate, bounded, viewer-scoped copies.
The bot uses only its own cup and public counts, with an explicit replay-only
strategy contract. Permanent loss of the final die uses the shared elimination hook.

## Shared score-sheet feedback

Yahtzee, Dice General and Balut use `GameRoomFiveDiceSounds`, through their
existing `event_sound_cues` hooks. `roll(dice)` selects the ordinary roll or
roll plus five-equal feedback. `score(column: nil, effect: nil, zero: false,
recording: nil)` selects a non-card recording cue. Columns 1–6 reuse the
combined `kosciane_column_*` recordings; do not split their timing or
re-encode them in a build. Effects are `:bonus`, `:complete`, `:failure` and
`:doubled`. A zero adds `five_dice_zero` (the user-selected DENY_SOUND), but
never duplicates a school failure. Other games retain their existing `lose1`.
General's history can supply its already selected `recording` unchanged.
The existing `win1`, `draw2` and `cht-bank` roles now use the selected
`five_dice_bonus`, `five_dice_doubled` and `five_dice_record` recordings only
inside this helper. Bonus/doubled column cues concatenate the original column
prefix with the complete new jingle, through the explicit authoring tool
`tools/author-five-dice-feedback.rb`. Old column assets remain available for
captured recordings; no action gains a cue that it did not previously have.

The helper only selects names. Games retain scoring and the meaning of each
effect; for example, zero in Yahtzee Misery is not a failed combination, and
an ordinary Balut zero does not revoke General's school bonuses. Shared
presentation still owns event order, deduplication, playback, volume and output
gates. No helper may publish moves, use the game RNG or start an audio worker.

Balut's table entries and game points are separate. Its feedback explains new
category points and changes to the total-score adjustment before reporting the
new game total. The native table and V readout share `balut_row_status`;
`BalutScoring.row_points_possible?` determines whether remaining entries can
still earn category points. It never changes the score or legal actions.

Regressions: `test/games/five_dice/shared_sounds_test.rb`,
`balut_feedback_test.rb`, `balut_grid_native_test.rb`,
`score_sounds_playback_test.rb` and `feedback_contract_test.rb` in the same
directory. Also run the three games' model contracts and the affected native,
localization and rulebook checks. A names-only test does not prove playback.

For end-of-match feedback, distinguish one winner, several winners ahead of
other players, and a draw of everyone. The sheet, history and cue recipients
must agree. Observers do not get a victory or defeat cue. Games using
`SharedWins` supply the actual winners of their own rules: for example Bingo's
final winning tickets, not the players who collected the most earlier awards.
See the [three-seat score-sheet test](../test/games/five_dice/shared_win_test.rb)
and [Bingo final award](../test/games/bingo/final_award_test.rb).
