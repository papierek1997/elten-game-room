# Quota trick-taking variants

Rule references consulted on 2 December 2026:

- John McLeod, [Mizerka](https://www.pagat.com/quotawhist/mizerka.html),
  including the description supplied by Michał Wojwoda: 13-card hands,
  13-card talon, contract selection after six cards, one batch exchange per
  player, 7/5/1 and reversed 1/5/7 targets, and 18 contracts.
- John McLeod, [Sergeant Major](https://www.pagat.com/quotawhist/sergeant.html),
  four-handed description supplied by Bryan Weaver: all 52 cards dealt,
  5/4/2/2 targets, competing offers prioritised by card rank, competition
  between creditors and avoidance of passing to the left when possible.
- [French Tarot](https://www.pagat.com/tarot/frtarot.html), used to check
  terminology, card ranks, follow-suit and trump obligations, the Excuse,
  card-point thresholds and the basic contract calculation.

The player rulebooks are independently written explanations of the implemented
Power Games variants. They are not reproductions of the referenced texts.

## Explicit choices in this implementation

The four-player source does not specify a match endpoint or a unique algorithm
for allocating every exchange obligation. Power Games offers deals per player
(three by default, twelve total) and a score target (disabled by default).
Either positive limit ends the match after full settlement of the deal.
Among feasible integer exchange allocations, the implementation maximises
distinct creditor/debtor pairs, then minimises cards passed to a giver's left.
All offers precede returns; higher same-suit offers get higher returns.

The new variants use ordinary follow-suit, without mandatory trumping or
overtaking. They do not change the existing Polish 3-5-8 contract schedule.
Mizerka does not implement a house-rule limit of seven/five/one exchange cards.

The French Tarot book describes the existing Power Games options and their
scoring, including individual Petit-au-bout and declarer-only handfuls.
It explicitly distinguishes these from federation rules and does not claim
that unsupported slam or lone-Petit annulment rules are implemented.
