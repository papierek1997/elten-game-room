# Power Games

Power Games is a collection of games for ELTEN users. Meet friends at a table,
join an open game, watch others play or take on bots in games that support them.

ELTEN reads out cards, boards, scores and events, while sounds help you follow
the action. Tables, chat, history and help work in a familiar way across games.
This guide explains how to use the program; each game's rules explain its
gameplay, scoring and controls.

## Contents

- [Getting started](#getting-started)
- [What you can play](#what-you-can-play)
- [Tables and playing together](#tables-and-playing-together)
- [Controls and help](#controls-and-help)
- [Deathmatch map editor](#deathmatch-map-editor)
- [The widget and quick table creation](#the-widget-and-quick-table-creation)
- [Notifications](#notifications)
- [Sounds and playing in the background](#sounds-and-playing-in-the-background)
- [Languages](#languages)
- [Saved games and history](#saved-games-and-history)
  - [Saving a game to resume later](#saving-a-game-to-resume-later)
  - [Histories and replays](#histories-and-replays)
- [Leaderboards](#leaderboards)
- [Statistics](#statistics)
- [Shortcut reference](#shortcut-reference)
- [Tournaments](#tournaments)
  - [Signing up and choosing a partner](#signing-up-and-choosing-a-partner)
  - [Starting a match](#starting-a-match)
  - [Creating a tournament](#creating-a-tournament)
  - [Points and ties](#points-and-ties)
- [Helping improve the program](#helping-improve-the-program)
  - [Reporting errors in questions](#reporting-errors-in-questions)
  - [Your own question sets](#your-own-question-sets)
- [Authors and licence](#authors-and-licence)

## Getting started

Power Games requires ELTEN 3.0.5 or later. Stereo headphones are recommended
for audio games, where the direction of sound matters.

1. Open Power Games from ELTEN's program list.
2. Select “Create a new table”, choose a game and configure its variant.
   You can also make the table private in this form.
3. Invite other players or add bots if the game supports them.
   For a team game, choose and confirm the teams.
4. Select “Start game”. F1 explains the available actions;
   Ctrl+F1 opens the game's rules.

To play at an existing table, choose “Join a table”, then select a game and a
table. You can also accept an invitation or choose a table in the widget on
ELTEN’s main screen. Whether you’re creating a table or joining one, you’ll hear
a short description after each game’s name.

Opening Power Games again in the same copy of ELTEN returns to its existing
window rather than opening another one. At startup, the program may offer
an update. Declining does not prevent you from entering, but make sure
everyone has an up-to-date version before playing together.

Read about changes in “What's new”. As in this guide, H moves to the next
heading, Shift+H to the previous one, and Escape closes the document.

If server features are unavailable, Power Games explains at entry what is
restricted and how to try restoring access. Ordinary tables still work, but
you cannot open rankings or tournaments, and the program will not send
statistics or ranking results. Developer mode always disables statistics;
rankings can still work when the server permits access.

## What you can play

Power Games includes 60 games, ranging from cards and board games to word
games, typing practice and games built around listening and quick reactions.

- Card games: 3-5-8, 99, 1000 miles, Biblios, Blackjack, Bouillabaisse,
  Bridge, Belote, Cribbage, French Tarot, Hearts, Jass, Makao, Spades, Poker,
  Rummy, Scopa, 1000 card game (Thousand), UNO, War and Scientific War.
- Board and strategy games: Ludo, Ludo: two gates (eight pawns
  each), Four in a Row, Go, Tic-tac-toe, Mahjong,
  Mancala, Monopoly, Reversi, Battleships, Chess, Backgammon, Checkers and Duck Racing.
- Dice and dominoes: Balut, Blackjack Dice, Cat, head, tail, Dice General,
  Domino, Farkle, Liar's dice, Mexican Train, Dice poker and Yahtzee.
- Other games of chance: Bingo and Roulette.
- Words and knowledge: Cash Auction, Krowa, Typoholism, Countries and cities, Quiz Party,
  Scrabble and Taboo.
- Action games: Billiards, Axel Pong, Audio Ball, Darts and Deathmatch.
- Real-time strategy: Power Empires. Build a settlement and command your army in a solo campaign or a skirmish at the table.

Games use virtual chips only.

Variants, player counts and bot support depend on the game. You can read
each game's rules in the program before creating a table.

## Tables and playing together

### Public and private tables

Public tables appear in the table list. Private tables stay off that list
and are intended for invited players. Each table's description gives the
game, host, main settings and current state of play.

In the table list or widget, you can check a table before joining:

- Ctrl+R reads the selected table's variant and settings.
- Ctrl+W lists its players and spectators.

### Inviting and watching

At a table, Ctrl+I lets you invite someone who is online; Ctrl+Shift+I lets
you choose a contact. Accept invitations through an ELTEN notification,
the context menu or Ctrl+J. Ctrl+J works throughout Power Games,
including the widget. The exception is the Power Empires map, where Ctrl+J
selects catapults. There, accept invitations from the context menu, or move
to chat and press Ctrl+J.

Where spectators are supported, you can watch without taking a player's
seat. Watching does not give you access to hidden cards or answers.

Ctrl+Shift+O changes your own role to player or spectator for the next game,
where available. To change someone else's role, the host selects them
on the user list and uses Ctrl+Shift+P or the corresponding context-menu
action. Choosing a role for the next game is different from replacing
someone during the current game.

Enter on the user list opens ELTEN's usual user menu. From there you can
send a message, add someone to your contacts or call them.

### Voice conversation

“Create voice conversation” creates an ELTEN conference channel.
Enter a name, choose public or hidden visibility and optionally set a password.
A hidden channel stays off the ordinary conference list; hiding it does not
replace password protection.

The others hear an invitation and get a “Join voice conversation” button
at the table. No extra dialog opens automatically. After joining, the button
changes to “Disconnect voice conversation”. You can leave the conference
without leaving the table, then join again later.

When the channel creator disconnects, the table invitation disappears.
People already connected can keep talking. Switching from another conference
requires confirmation. Your microphone and push-to-talk settings stay unchanged.

If you try to leave the table while connected to its conference, you have three
choices:

- “No” — stay at the table and keep talking.
- “Yes” — leave both the table and the conversation.
- “Leave only the table” — leave the table but keep talking.

Ctrl+Shift+M or the table's context menu mutes or unmutes your microphone;
a message confirms its state. While connected, “Channel space” appears after
the conversation button. Use the arrow keys to move and Shift+Left or
Shift+Right to turn, just as in the conference window.

Taboo requires communication with the other players. You can use an ELTEN
conference, another communication app or play in person.

### The host, bots and teams

The host prepares the table, starts games and manages its participants.
In games with bot support, Ctrl+O adds a named computer opponent
to the user list.

On that list, the host can select a person and use:

- Ctrl+M to transfer hosting to them.
- Ctrl+Shift+R to replace a player with a present spectator or a bot,
  if the game and its current stage allow it.

Another participant can take over when the host leaves. Supported games
replace a departing player with a bot. Each game's rules explain replacement
limits and what happens after a disconnection; tournament matches also have
the restrictions described in the tournament chapter.

Set up teams in a separate window. You can draw teams at random or select a
player and press Enter to change their team. Use Shift+Up or Shift+Down to change
the order of the players. Confirm the teams to return to the table, then choose
“Start game”. You can keep the same teams if you play again with the same people.

You do not have to close the table to play again. The host can end the
current game with Ctrl+Q and change the next game's settings with Ctrl+X
between games. Both actions are also in the table menu.

Many games offer a turn time limit and a bot delay. The default bot delay
is one second; it controls pace, not difficulty. The consequence of running
out of time depends on the game's rules.

“Leave” means that you leave. “Close the table for everyone” is a host action
that closes the whole table. Opening a menu, help or a leave confirmation
does not itself pause play.

## Controls and help

Tab and Shift+Tab move between the game area, chat, history, user list
and other parts of the window. Arrow keys navigate lists or the board.
Use the chosen game's controls to make a move.

Type in the Chat field and press Enter to send a message of up to
2000 characters, before or during a game. Text fields retain their usual
reading, selection and copying controls.

In games with a point limit, S reads it after the scores. At a table, Ctrl+T
reads the game duration and Ctrl+Shift+T the duration of the current or last
round. In games without separate rounds, both refer to the whole game.
Paused time is not counted.

Countries and Cities is the exception: it has no duration readouts, and Ctrl+T
still reads the answer time remaining. In Quiz Party, use Ctrl+Alt+T for the
remaining time; in War, that shortcut reads the battle number and limit.

You do not need to memorise every shortcut:

- F1 shows help for your current location and the available actions.
- Ctrl+F1 opens the rules for the game at the table, including its controls.
- Ctrl+R reads the table's variant and settings.
- The context menu shows available actions and their shortcuts.
- Ctrl+F4 reads connection latency, distinguishing HTTP, Communications
  and P2P connections where used.

The rules library in the main menu lets you learn a game before creating
a table. Each game name is followed by a short description. In the text,
H and Shift+H move between headings, K and Shift+K between links,
and Enter on a contents link goes to that chapter. Escape returns to
the previous window. Each game's help also has a separate shortcut list.

Some games provide personal settings or toggles through Ctrl+P and the table
menu. These change your own experience, not the shared variant set by the host.

Some games pause for five seconds between rounds. If you’re hosting and need more
time, press Shift+P in the game area during the break. Play stays paused until
you press Shift+P again. The next round then starts straight away. Everyone can
still use chat and history during the pause.

### Sorting cards and finding a playable move

In card games with suit or colour navigation, Left and Right jump straight to the
first card of the previous or next suit or colour. You hear its name and
the selected card. Up and Down browse the entire hand in displayed order,
including across suits or colours. If a command such as drawing a card
appears below the cards, press Down after the hand's last card to reach it.
The suit or colour cycle stays the same even when the cards are interleaved.

If your game supports sorting, use these shortcuts to arrange your hand:

- Shift+C sorts cards by suit or colour.
- Shift+H sorts cards by rank or value.

The game and variant determine the initial order. New cards follow your chosen
sort order. Where available, Shift+M restores the order in which you received
your cards.

If the hand is already sorted by suit, press Shift+C to reverse the order. For
cards sorted by rank, use Shift+H.

Z finds the next playable card or tile. Shift+Z finds the previous one. If there
is only one possible move, the shortcut may play it straight away. Press F1 in
the game area to check whether these shortcuts are available in your variant.

## Deathmatch map editor

Select “Deathmatch map editor” immediately before Settings in the main menu.
Create a new map, open your own DAT file, or open one of the 41 original RTR
maps as a copy. Originals are never overwritten. This guide is also available
inside the editor: choose “How to create maps” when the editor starts, or
press H on the map.

### Your first map step by step

1. Choose “New map”, enter a name and, for example, 20 by 20 cells, and confirm.
   Every cell starts empty (value -1, plain floor).
2. Press T and choose a tile. Arrows play each tile's footstep sound; Enter
   confirms the choice.
3. Space places the selected tile on your current cell. Walk with the arrows
   and press Space on further cells.
4. Larger areas: stand in one corner and press 1, move to the opposite corner,
   press 2, then Enter. The rectangle gets the tile chosen with T. Enter does
   not confirm anything on the map; it only fills the rectangle.
5. Walls are tile 0 (Wall). Choose it with T and draw it the same way.
6. Quick drawing: X chooses a tile and immediately turns on automatic drawing.
   The empty cell under the cursor and every empty cell you walk onto get
   that tile. Painted cells are not changed. Z turns drawing off.
7. D places a door, G adds an ambient sound. C reads the current cell.
8. Shift+C tells you whether the map has eight spawn positions and can be
   played online. Ctrl+S saves the map.

Tiles are numbered as in the original RTR; the game does not name them.
Listen to a tile's footsteps in the palette before choosing it.

When creating a Deathmatch
table, saved maps appear after the originals in the Map list, marked
“(my map)” and followed by a recommended player count. The selected map's
content travels with the table; other players, including late entrants, do
not need your file. At an existing table you can return to its attached map
or select an original. To use a different custom map or an edited file,
create a new table.

### All editor shortcuts

A new map needs a name, width and height in cells, and an extra item count
from 0 to 128. Each dimension can be from 1 to 1001. Coordinates start at zero:
a 20 by 20 map runs from 0 to 19 on both axes.

- Arrows move one cell; Ctrl+arrows move ten. Up increases Y. Home and End
  go to the beginning and end of the current row. Movement plays a floor
  or door sound, with a separate cue at the edge. C reads coordinates,
  the tile and objects.
- T opens the palette: wall 0, plain floor -1 and materials 1 to 36.
  Moving the selection previews the sound; Space repeats it, Enter confirms
  and Escape cancels. On the map, Space places the selected tile.
- X chooses the automatic drawing tile and turns automatic drawing on; the
  empty cell under the cursor also gets that tile. Z toggles automatic
  drawing. It paints only cells with the value -1, never existing materials.
- 1 and 2 set opposite corners; Enter fills the rectangle. Period fills the
  current row, comma fills the column. Semicolon fills only -1 cells and
  reports the changed count. Row and column operations do not move the cursor.
- M lets you enter coordinates. I changes the dimensions. Shrinking requires
  confirmation of how many cells and objects would be removed; cancelling
  leaves everything unchanged.
- D places or removes a door. G selects an ambient sound with preview.
  Delete or R removes objects at the current cell. Existing category 1–3
  objects are preserved and announced, but cannot be created.
- L changes the extra item count; N changes the map name. Slash or Ctrl+O
  opens another map; Ctrl+N creates a new one. Renaming the map does not
  rename an already saved file.
- Shift+C reports dimensions, walkable cells, the largest connected area,
  recommended player count and whether eight spawn positions can be found.
  It also reports online availability and the compressed data size against
  a 3072-byte limit. A separate 65536-cell limit also applies; cell count
  alone does not determine data size. Oversized or unfinished maps can still
  be edited and saved locally.
- Ctrl+Z undoes the last edit. History holds up to 50 operations; large fills
  or resizes may evict older entries sooner. Ctrl+S saves. Escape with unsaved
  changes offers save, discard or cancel.
- H opens this guide. Tab reaches the map actions button. F1 opens shared
  help; F2/F3 and Shift+F2/F3 control volume as in other windows. Drawing
  shortcuts work only while the map field has focus.

### Files and limits

Files are stored in `rtr_maps` under Power Games local data in the current
ELTEN profile, not in the installation directory. The save announcement gives
the full path. The previous version is kept as `.dat.bak`. A temporary file
is verified before replacing the map. Files opened from outside that directory
are saved as local copies. The file limit is 32 MiB and the object limit is
10000. Unknown tile values and unrecognized object fragments are not silently
repaired; loading presents a single warning summary.

## The widget and quick table creation

The widget on ELTEN's main screen lets you browse tables without opening
Power Games' main menu. Select a table, check its settings and participants
or accept an invitation.

Ctrl+N opens the game picker for a new table. Ctrl+O reads a short description
of the selected table's game; “Game description” in the context menu does
the same. R refreshes the list. It also refreshes on entry and every five
seconds while you use the widget.

In Settings → Widget, enable the widget, choose the games shown and,
if you prefer, restrict the list to tables created by your contacts.

Widget shortcuts cannot create another table while your table window is
open. If you are still at a table but its window is closed, you can choose
“Return to the table” when you try to create a new one.

### Your own table creation shortcuts

Save a frequently used configuration under one of 30 shortcuts:
Ctrl+1 through Ctrl+0, Alt+1 through Alt+0 or Shift+1 through Shift+0.

1. Open Settings → Widget.
2. Tab to the table creation shortcuts list.
3. Select an entry and press Enter, or press the shortcut itself
   to select its entry directly.
4. Choose a game, configure the table and confirm the assignment.

Using the shortcut in the widget creates a table with those settings;
it does not start play. The assignment is saved immediately, even if
you later close Settings with “Cancel”. Enter changes an assignment;
the list's menu lets you remove it.

Assigned configurations also appear in the widget's context menu,
with their names and shortcuts. Unassigned entries are not shown.

## Notifications

In Settings → Notification settings, choose the games whose new public
tables you want to hear about. You can restrict these notices to tables
created by your contacts.

Separately, choose whether to show invitations from everyone, contacts only
or nobody. Invitations and new-table notices have different sounds.
The description gives the game and its main settings; Ctrl+R reads
the full table settings.

Use the Blacklist to hide invitations from particular users.
Ctrl+N adds a person, Delete removes the selected one, and Save confirms
your changes.
Invitation filters and the blacklist do not block invitations to tournament matches.

In Settings → Lobby announcements, choose which announcements are read
in the program's main window.

## Sounds and playing in the background

Adjust volume without leaving the game:

- F2 — quieter.
- F3 — louder.
- Shift+F2 — previous sound group.
- Shift+F3 — next sound group.
- Ctrl+F2 — enable or disable additional game sound effects.
- Ctrl+F5 / Ctrl+F6 — lower or raise all Power Games sounds.
- Shift+F5 / Shift+F6 — lower or raise background music in all games.
- Shift+F7 — toggle music.
- Ctrl+F7 — mute or restore Power Games sounds.

The F5 and F6 shortcuts change the volume by one percentage point. Hold
a shortcut to adjust the level faster. When you release it after holding,
you hear the final level.

F2 and F3 adjust the selected group. Control all sounds together or
separate groups for gameplay, chat, people joining and leaving, and invitations
and notifications. The same levels are in Settings → Sounds.
Ctrl+F2 does not silence sounds essential to play, such as the ball
or cues in listening challenges.

In the same category, choose your own background music: select a local audio
or MIDI file and a volume separately for menus and gameplay. Both are off
by default. During a game, the gameplay track replaces the menu track;
afterwards the menu track returns. These choices affect only what you hear.

Use “All game background music” to adjust gameplay music together, including
the music enabled in Krowa's settings. The menu background has its own level.
In Duck Racing, the background goes quiet during Simon, Audio Ball and Axel Pong.

On the first launch, Power Games offers to download optional game soundtracks
(about 84 MB). You can download them later under Settings → Sounds, using
“Download game soundtracks”. Once installed, the button becomes “Remove
downloaded game soundtracks”. If the download stops after some tracks have
been saved, you can resume it or remove those tracks. Background music is off by default.
Turn it on with Shift+F7 or select “Play music in Power Games” under Sounds.
Shift+F7 and Ctrl+F7 keep your volume levels. In Settings, both shortcuts
toggle the corresponding checkboxes. Choose Save to apply the changes or
press Escape to discard them. If you enable a custom in-game
file, it takes priority.
“Game soundtrack volume” applies to both. On either background music control,
press Up to raise the volume or Down to lower it.

In Typoholism's Survival mode, music marks the time you have to type each word.
It plays by default even with background music off. Set its volume in the
Typoholism settings.

3D sound (HRTF) is on by default. In supported games, it helps identify
players by the direction of their moves: you hear yourself in the centre
and others in front of you, from left to right according to their seats.
Use the list below the switch to choose which games use HRTF, including
Billiards. Axel Pong, Audio Ball, Darts, Power Empires and Deathmatch have their own sound layout
and are not affected by this setting.
Shared effects, such as winning or shuffling, stay in the centre.

Moving to messages, a conference or another program does not pause play.
In Settings → General, choose separately:

- whether table announcements are spoken outside the table window;
- whether to play your turn signal;
- whether switching windows mutes all games, only audio games
  (Axel Pong, Audio Ball, Darts, Power Empires and Deathmatch) or none.

Game sounds are not muted by default. Background muting does not silence
the separate turn signal, chat, invitations or people joining and leaving.
These settings apply both elsewhere in ELTEN and in other programs.

### Connections in audio games

When creating an Axel Pong or Audio Ball table, you can enable “Full P2P”:
direct connections between participants where their networks allow them.
It is off by default. Enabling it shows the P2P participant limit,
initially eight, including spectators. ELTEN can use a relay server
when a direct connection is unavailable. Ctrl+F4 reports the connection
type and latency.

## Languages

Choose Power Games' interface language in Settings → General. English,
Polish, Czech, Spanish and Russian are available; this does not change
ELTEN's language. To apply the choice throughout Power Games, including
the widget, close ELTEN completely and start it again. F12 does not reload
the program.

The optional “Known languages” list lets you select other languages you
understand. If a translation is missing in the main language, the program
tries those selected languages, then English.

In games that offer the choice, select the language of questions, cards
or dictionaries separately in the game settings. New tables default to
the host's interface language, or English if matching content is unavailable.
Your saved settings take precedence. Joining a table or resuming a game
does not change its language.

## Saved games and history

### Saving a game to resume later

In supported ordinary games, the host can use Ctrl+S to save progress
to their account and close the table. The table closes only after saving
succeeds. Saves are stored on the server, so you can resume on another
computer. Not every game or stage supports saving.

Choose “Saved games” → “Games to resume” in the main menu. The program
creates a table where the participants can gather again. The save is removed
from the account only once play resumes, not while waiting for players.
To stop again later, save the current progress.

Tournament games cannot be saved or resumed from a file. Histories and
replays are different: they let you review a game, not continue playing it.

### History at the table

History contains game events, chat and changes at the table. Read it
as ordinary text or use these shortcuts:

- Ctrl+Comma — previous entry in the selected category.
- Ctrl+Period — next entry in the selected category.
- Ctrl+Shift+Comma — previous category.
- Ctrl+Shift+Period — next category.
- Ctrl+Home — first entry in the category.
- Ctrl+End — last entry in the category.

You can read chat, game events and room events separately or all together.
The comma and period shortcuts also work while typing a message.
Ctrl+Home and Ctrl+End retain their usual text navigation in editable fields.

### Histories and replays

Press Ctrl+Shift+S to save a text history of a turn-based game or an audio
replay of Axel Pong or Audio Ball to your library without closing the table.

Recording is off by default in Axel Pong and Audio Ball. Press Ctrl+P,
select “Record replays” and save your settings. Each game remembers your
choice separately. Ctrl+Shift+S saves only the part of the match from the
start of recording until you press the shortcut.

Choose “Saved games” → “Histories and replays”. Select an entry and press Enter.
A history opens as text. A replay opens in the player.

### Replay controls

In the playback field, use these keys without Ctrl:

- Space — play or pause.
- Left or Right — go back or forward five seconds.
- A and N — previous and next action.
- G and H — previous and next point.
- U and J — previous and next set.
- K and E — start and end of the recording.
- S — hear the score.
- T — hear who is serving.
- L — check your position in the recording.
- 1 and 2 — switch perspectives. In Axel Pong doubles, you can also use 3 and 4.

Press Tab to change the listening perspective or playback speed. Not every
recording has sets. Press F1 or open the context menu to find out which commands
you can use at the current position.

### Storing and sharing recordings

The library uses Power Games' own folder on this computer, separately
for each account. Opening it detects added files and removes missing files
from the list. The context menu lets you rename, export a copy, send
or delete a record. Deleting removes the library file, not its exported copies.

Ctrl+M opens “Import from messages”. Preview a received record before adding
it to the library. Only after it has been added does the program ask
whether to delete the message. The sender's sent copy is removed automatically
after delivery is confirmed, but their library file remains.
Ctrl+I imports a file from disk. Before sharing a history, remember
that it may contain the table chat.

## Leaderboards

Choose “Leaderboards” in the main menu, then a game. Leaderboards compare
players' results; win, loss and goal totals are listed separately
under “Statistics”.

### Typoholism

Survival has a separate leaderboard for each difficulty. At the end of a match,
your best round counts towards your personal record. A new record is saved to
your account. Other players see the score only if you choose to publish it.

### Darts

Choose Darts, a difficulty, and then either Best three-dart round or Best average
score. Each list shows 30 results, with no more than three from one player.
Higher scores rank first; shorter throw times break a tie.

Your records are saved privately. To share them, open Darts settings at the table
with Ctrl+P and enable publication. You can also publish previously saved records.
A separate option removes your public results while keeping the private copies.
Turning publication off only stops new results from being shared.

In the same settings, you can have new personal records appear in the table
history. Only you will see those entries.

### Krowa

- Word leaderboards favour fewer guesses. Search by a word or part of one.
- Daily Krowa has a separate leaderboard for each day, also ordered by guesses.
  Today's word stays hidden; earlier solutions become available after their day ends.
- The solo and team variants of Word Tower have separate leaderboards. The solo leaderboard includes published runs in progress.
  Each leaderboard shows one best score per person who published a result.
  The more words you solve, the higher you place. Press Enter on a result to see its rounds.

After guessing a word in Random Word or Daily Krowa, choose “Publish”,
“Publish without attempt list” or “Do not publish”. The same choices
are offered when publishing a Word Tower result. Lists contain checked guesses in the order made.
“Publish” is selected by default; Left and Right change the choice,
Enter confirms and Escape closes the window without publishing.

Select a player's result in a word or daily leaderboard and press Tab
to read their guesses and matching-letter counts. In Word Tower details,
select a round first. Daily attempt lists become public the following day,
using the server's date in Poland. Results without a recorded list say so.

The context menu for a word or a previous day's results lets you look up
its definition. Escape from a daily leaderboard returns to the date list
with the selection preserved. Your gallery keeps your attempts whether
or not you publish them: select a word and press Tab to read its list.

## Statistics

Choose “Statistics” in the main menu, then “General”, “Axel Pong”
or “Audio Ball”. Statistics do not assign leaderboard places.

### General

The overview shows activity in Power Games, including games started
and completed. Choose a period and view the breakdown by game
and by play with people, bots or alone.

Ctrl+W in the main menu opens the overview of people currently at tables,
with table and participant counts. In the table list, the same shortcut
has a different purpose: it reads the selected table's participants.

### Axel Pong and Audio Ball

Choose Single or Doubles. Initially, you see your own results across all
recorded matches: matches played, wins, losses, match balance, goals scored,
goals conceded and goal balance. A balance is the difference between wins
and losses, or between goals scored and conceded.

Below the results is a list of opponents, or opposing pairs in doubles.
Each entry gives matches played, won and lost in the selected period.
Enter shows results against that person or pair across the available periods.

Tab moves to the period selector: the last 7 days, 30 days, six months,
year or all time. “Choose player” opens someone else's statistics,
“My statistics” returns to yours, and “Refresh” retrieves current data.

Results are saved automatically after a match if both sides consist entirely
of people at the end. In doubles, each teammate receives the full team result;
Audio Ball sums goals across all sets. Tournament matches also count,
including the goal scores awarded for forfeits.

## Shortcut reference

This list covers the program's common controls. Use F1 for a specific game's commands. Some actions depend on your role, the game and its current stage. Single-letter shortcuts such as R or Z apply to the indicated list or game area, not to typing messages.

### Help and common controls

- F1 — help for the current location.
- Ctrl+F1 — rules for the game at the table.
- Ctrl+J — accept invitations in Power Games and the widget.
- Ctrl+Shift+J — decline invitations in the Power Games main menu.
- Ctrl+T — tournaments; Ctrl+Shift+T — your tournaments only. Both work in the lobby and widget.
- F2 — lower the selected sound group's volume.
- F3 — raise the selected sound group's volume.
- Shift+F2 — select the previous sound group.
- Shift+F3 — select the next sound group.
- Ctrl+F2 — enable or disable additional game sound effects.
- Ctrl+F5 / Ctrl+F6 — lower or raise all Power Games sounds.
- Shift+F5 / Shift+F6 — lower or raise background music in all games.
- Shift+F7 — toggle music.
- Ctrl+F7 — mute or restore Power Games sounds.
- Ctrl+F4 — read connection latency.

### At a table

- Ctrl+R — table variant and settings.
- Ctrl+I — invite an online user.
- Ctrl+Shift+I — invite a contact.
- Ctrl+O — add a bot; for the host, where available.
- Ctrl+Shift+O — choose to play or spectate in the next game.
- Ctrl+Shift+M — mute or unmute your microphone in the table conference.
- Ctrl+P — personal settings or a personal toggle, in games that provide one.
- Shift+P — the host pauses or resumes play during a break between rounds.
- Ctrl+S — save the game and close the table; for the host, in supported games outside tournaments.
- Ctrl+Shift+S — keep text history or an audio-game replay in the library without closing the game.
- Ctrl+Q — end the current game without closing the table; for the host.
- Ctrl+X — change settings for the next game; for the host, outside text editing.

### On the table user list

- Enter — ELTEN's user menu for the selected person.
- Ctrl+M — transfer hosting to the selected person; for the host.
- Ctrl+Shift+R — replace the selected player; for the host.
- Ctrl+Shift+P — choose whether the selected person will play or observe the next game; for the host, on the users list.

### In the table list and widget

- Ctrl+R — selected table settings before joining.
- Ctrl+W — players and spectators at the selected table.
- Ctrl+O — short description of the selected table's game; in the widget.
- Ctrl+N — create a new table; in the widget.
- R — refresh the widget manually.
- Ctrl+1 through Ctrl+0 — the first ten saved table configurations; in the widget.
- Alt+1 through Alt+0 — the next ten configurations; in the widget.
- Shift+1 through Shift+0 — the final ten configurations; in the widget.

Browsing entries and categories is covered in [the history chapter](#history-at-the-table).
Assigning your own shortcuts is covered in [the widget chapter](#your-own-table-creation-shortcuts).

## Tournaments

A tournament brings several games together into one competition. Power Games arranges the matches, records results and determines who plays whom next. You can join someone else's tournament or organise your own, for individual players or fixed pairs.

Deathmatch tournaments support all four modes. Team matches use two fixed pairs; the other modes allow two to eight players per table. Free-for-all requires a frag limit: unlimited matches cannot be used in a tournament. If a participant leaves a match in progress, play waits for their return instead of replacing them with a bot.

### Finding tournaments and getting back to yours

Choose “Tournaments” in the lobby. Select an event with the arrow keys and press Enter to open its action list. Tab moves between the list, its filter and the other controls. The filter lets you show:

- current tournaments, including those still accepting entries;
- completed tournaments, so you can look up their results.

Current tournaments put the ones you have joined or organise first, followed by those you can join, then all the others.

A tournament whose deadline has passed stays in the same place in “Current”, labelled “Deadline passed”. It moves to “Completed” only when all required matches have been resolved.

An abandoned tournament disappears after 14 days without activity before it starts, or 30 days without progress once it has started. Registrations and edits by the organiser renew that period before the start; match results renew it afterwards. Simply viewing a tournament does not. A future registration opening or start date is respected, so the tournament will not disappear before then. Completed tournaments keep their results.

Each entry includes the game, participant count and tournament status. These shortcuts are also available:

- Ctrl+N — create a tournament.
- Ctrl+R — refresh the list.
- Ctrl+O — open the selected tournament.
- Ctrl+D — join it.
- Ctrl+M — open its matches.
- Ctrl+W — open its standings.
- Ctrl+E — manage it.
- Ctrl+L — withdraw from it.

In the main menu or the widget, press Ctrl+T to browse tournaments or
Ctrl+Shift+T to see just yours. Ctrl+J opens table invitations, including
invitations to tournament matches. The context menu lists the actions currently
available and their shortcuts.

F1 explains the controls in the current window; Escape goes back. Closing a window does not withdraw you from a tournament.

### Tournament actions

Opening a tournament takes you straight to its actions. Choose one with the arrow keys and press Enter. The heading gives the tournament's name and status.

- “Tournament matches” — choose a fixture to play or look up the result of a completed match.
- “Standings” — tournament standings, including earlier phases.
- “Participants” — the people registered for the tournament.
- “Information and rules” — the organiser's description, game settings, competition format, qualification rules and dates.
- “Manage tournament” — the organiser's controls. Other participants do not have this option.

Joining, withdrawing and choosing a partner are offered when those actions are available.

### Participant list

Choose “Participants” to see the entrants. In team tournaments, each team appears once at the top, followed by people without partners. Enter on a team opens its members; Enter on a person opens ELTEN's usual user menu. Escape returns to the same team. Ctrl+R refreshes the list.

The organiser has these additional context-menu actions:

- Ctrl+I — invite people from the combined online and contacts list. Space selects people; Enter sends invitations to everyone selected. Registered and previously invited people are excluded.
- Delete — remove the selected participant after confirmation.
- Ctrl+L — view invited people with “Pending” or “Declined” status. This list does not resend invitations.

Inviting requires open registration. Participants can be removed before the tournament starts.

### Signing up and choosing a partner

Choose “Join tournament” to register. If the option is unavailable, check the status in the heading: registration may not have opened, may have closed, or the tournament may be full. If you are already registered, you do not need to join again. Before the tournament starts, you can withdraw with “Leave tournament”.

An organiser can invite you to register. This opens the tournament action list; you still choose “Join tournament” to sign up. It is not an invitation to a specific match.

You can also choose “Decline invitation”. New invitations remain valid while registration is open, without a separate expiry in days. An organiser cannot invite the same person again to that tournament, even after a decline. Declining does not prevent you from signing up yourself.

In a fixed-pair tournament, both players register individually first. Then:

1. Open “Team partner” and choose the person you want to play with.
2. They receive a partnership proposal and can accept or decline it. The same actions are available under “Team partner”.
3. Once accepted, both of you receive confirmation and your team appears in Participants.

You can have one outgoing proposal. Choosing someone else asks you to cancel the previous one. To change an established partnership, first confirm that you want to dissolve it. Your partner is notified.

At the start, the program keeps agreed pairs and randomly pairs the remaining entrants. The organiser cannot choose those partners. If an odd number remains without partners, or too few people have registered, the organiser gets a reason why the tournament cannot start. Once it starts, you keep the same partner and share a team result.

### Tournament notifications

The start notification opens the tournament matches. At the end of a phase,
one notification names the next phase and opens the standings for the phase
just completed. After the final, you receive only the tournament completion
notice. It gives your finishing place — your team's place in a team event —
and the winner or joint winners. Opening it shows the final standings.

Start and completion notices do not expire automatically.
Match invitations last five minutes and bypass invitation filters
and the blacklist. All these notifications still respect sound settings
and ELTEN's notification mute.

### Starting a match

You do not need to create a separate table or find one among the public games.

1. Open your tournament — you can use Ctrl+Shift+T from the lobby or widget — and choose “Tournament matches”.
2. Select one of your unplayed matches and press Enter or Ctrl+G, or choose “Play” from its context menu. Confirm to open a table with the tournament settings and invite the other participants.
3. The others accept the ordinary table invitation through an ELTEN notification or Ctrl+J and join the table directly.
4. Once everyone is at the table, its host chooses “Start game”. From there, use the game's usual controls.

Any participant in that match can open its table; the organiser need not be present. The table's user list shows who has joined.

Anyone not assigned to that match automatically joins as a spectator, even before the game starts. This includes tournament participants who are scheduled to play a different match.

An invitation lasts five minutes. Declining it, letting it expire or leaving the table before the match starts does not count as a loss or withdraw you from the tournament. Choose “Play” again to return to the existing table and invite anyone still missing. Once play begins, the return rules below apply.

Leave your current table in this copy of Power Games before entering the match. If an empty table was closed before play began, you can open the match again. A game that has already started is not automatically replaced with a new one. After losing your connection, return to the same table while it is still open.

### Match list

“Tournament matches” opens on the current tournament phase. The first item gives its name, such as “Quarterfinals”, and the number of completed matches. Your unfinished matches come next, followed by everyone else's unfinished matches, then all completed matches. Everyone sees the full list.

Press Tab to select a phase. You can browse earlier phases here. If you are viewing the current phase, the list follows the next one when it begins. Refreshing keeps the selected match as long as it is still visible.

Enter on a completed match tells you it has already been played. Open its result with Ctrl+W or “Result details” in the context menu. The same menu shows the available actions and their shortcuts: Ctrl+G to play and Ctrl+F to award a forfeit. Ctrl+F opens the organiser's settlement form when the match is not being played.

Completed match entries also show the game score when available. If a return match with the same opponents is still scheduled, the context menu offers “Play return match” on Ctrl+G. It sends the usual invitations without starting play automatically.

### Standings

“Standings” opens directly on a standings list showing place, participant, tournament points and matches played. Tab moves to the phase selector. Completed game results are recorded automatically; you do not need to copy them from the game history.

Game scores, sometimes called small points, are the scores within a game,
such as goals, rather than tournament points. Games supporting them show the available totals scored and conceded, and their difference. A missing score from one match neither hides the other totals nor counts as zero. Lower scores are better in UNO, Domino, Mexican Train and elimination Rummy. Audio Ball counts points across all sets. Participants still sharing a place are listed with fewer matches played first; this display order does not decide qualification.

### Saving and returning after a disconnection

No tournament game can be saved or resumed from a file. The save command and Ctrl+S are unavailable, but Ctrl+Shift+S still keeps text history or an audio-game replay.

Once an individual match has started, play pauses if a player disconnects. Each player has a total of five minutes to return during that match. Returning stops the clock but does not reset the allowance. Rejoin the same table on the same account to continue with your cards, score and remaining turn time intact.

In a one-on-one match, exceeding the allowance gives the opponent the win.
With more players, the disconnected player places last. The others play on
if the game allows it. Otherwise their places come from completed rounds;
with no completed round, the remaining players share first place.

This automatic allowance applies to individual matches, not team matches.
An unanswered invitation does not count as a defeat.

### Protecting hidden hands

In tournament 1000 miles, Spades, Bridge, 1000 card game, 3-5-8, 99, Poker, War,
Rummy, Makao, Biblios, Bouillabaisse, Scopa, Cribbage, Belote, Jass, Hearts, French Tarot
and UNO, the server deals cards privately to each
player. The same applies to Domino and Mexican Train tiles, Scrabble letters
and Mahjong tiles. Other players, spectators and the host do not receive
your unrevealed hand or the undealt deck or wall. Cards and tiles are revealed
when needed for a play or scoring.

This protection has limits. Cards passed to another player, captured in War
or returned to the deck do not remain fully private, although the ordinary
interface still hides other hands. This also applies to a whole hand passed
in UNO. Choosing an opening card or starting player may require some cards
or tiles to be revealed. The game rules do not change.

These matches do not allow bots or replacement players. Rejoin the same
table on the same account to recover your hand; a change of host does not
expose it. The saving restrictions and return allowance described above
still apply. Keeping a table open does not extend that allowance.

In tournament Taboo, only the describer and opposing team receive the phrase
and forbidden words, not a guessing host. Phrases are available for review
after the turn. If the describer disconnects, they must return before
the score can be approved; they cannot be replaced.

Ordinary games retain bots, replacements and saving where supported.

### Creating a tournament

Press Ctrl+N on the tournament list. Choose the game, then its variant and ordinary table settings. Confirm these to reach the tournament form. Use Tab to move between fields, arrow keys to change list selections and Space to toggle checkboxes.

- Tournament name — the name other players will see.
- Organizer's notes — optional text shown in the tournament rules.
- Format — “Round robin” or “Groups and knockout”, explained below.
- Participant limit — the maximum number of registered people, up to 128. The suggested limit is 16 or fewer, depending on the format. This counts people, not teams, even in pair tournaments. You do not have to fill every place before starting.
- Players per match — the number at one table, not in the whole tournament. This choice appears when the game supports more than one match size.
- Return matches — an extra fixture with the same players and a different seat order. This setting applies to round robin and group matches; knockout rounds and the final have separate settings.
- “Dates and playing hours” — optional registration dates, start time and permitted playing periods.

Additional fields depend on the game and format. Return matches are off by default. Publish the tournament when you are ready; filling in the form alone does not make it public.

Use “Back” to revisit the game settings without losing anything you have entered in the tournament form.

Publishing also registers you as a participant. If you only want to organise, withdraw before the start. You will still be the organiser.

### Round robin

In two-player matches, everyone plays every opponent. Four players produce six matches, or twelve with return matches. In a fixed-pair tournament, the pairs compete in place of individual players. The player or pair at the top of the final standings wins.

For larger tables, you can choose how the line-ups are arranged:

- “All possible compositions” — every combination of the chosen size gets a match. Four participants playing three at a time produce four different line-ups.
- “Rotating compositions; equal appearances” — players take part in changing line-ups, with everyone playing equally often, without requiring every possible combination.

All combinations can produce a great many games in a large tournament. If the plan exceeds the match limit, reduce the participant count, turn off return matches or choose rotating compositions.

### Groups and knockout

This format supports one-against-one matches and matches between two fixed pairs. You earn points in a group first. After qualifying for the knockout stage, you must beat successive opponents to stay in the competition.

#### Group stage

The program divides participants into groups as evenly as possible, usually three or four players or pairs each. Four participants form two groups of two. You play everyone in your group, including return matches if the organiser enabled them.

The number qualifying depends on the entry count and is chosen to fit a knockout bracket. The group stage does not always eliminate anyone: with eight participants, everyone advances and group places determine the knockout opponents. With nine, there are three groups of three; the group winners and the best runner-up advance.

When comparing candidates for extra qualifying places across unequal groups, results against the last-placed participant in the larger group are left out of that comparison. This gives the candidates the same number of matches. If a tie still prevents qualification or knockout pairings from being decided, the program prepares additional tie-break matches.

#### Knockout rounds and the final

A higher group placing is paired with a lower one, preferably from another group. With two groups of four, for example, the pairings are:

- first in group A against fourth in group B;
- second in group A against third in group B;
- third in group A against second in group B;
- fourth in group A against first in group B.

These are four different pairings, not repeats of the same matches. Winners advance along the bracket and losers are eliminated. The next round is prepared once all matches in the previous round are decided. With only two players or two pairs, the tournament goes straight to a final.

The organiser chooses a match format for the knockout rounds and, separately, for the final:

- “No” return match — a single game decides who advances. A draw requires another game.
- “Yes” — two games with a different seat order. Tournament points from both games are added together. If tied, the program compares the games' own scores where available; if that still does not decide a winner, an extra match is played.
- “Play until a specified number of wins” — keep playing until one side reaches the chosen number of victories, such as two. This does not mean two games: at 1–1, a third is needed, and draws do not count as wins.

### Points and ties

Tournament points are separate from the game's own score. Each match earns you:

- 2 points for each opponent you finish ahead of;
- 1 point for each opponent you tie with;
- 0 points for each opponent who finishes ahead of you.

A two-player match still awards 2–0 for a win or 1–1 for a draw. With no ties, three players receive 4–2–0 and four receive 6–4–2–0. If two players share first place in a three-player match, they receive 3 points each and the third receives 0. If all three tie, each receives 2 points.

A team counts as one participant. A match between two teams therefore awards 2–0 or 1–1, regardless of team size. Team members do not receive separate allocations of points.

Match placings follow the game's outcome and scores. If the game does not provide enough information to rank the remaining participants, they share the place below the winner. In round robin and groups, a return fixture earns its own points.

If participants have the same number of tournament points, the game breaks the
tie by comparing:

1. Tournament points from matches between the tied participants. These count only if each tied participant has played every other tied participant the same number of times.
2. The difference between scores for and against in the game itself.
3. The total scored in the game itself.

The last two comparisons require scores for every match played by each
participant still tied. In games where a lower score wins, a lower difference and
a lower total are better.

If the tie stands, the participants share a place. For example, if two players
tie for first, the next player is third. If the tie affects qualification, extra
matches decide who advances.

Players eliminated at the same knockout stage share a place. Scores are
not compared between players eliminated from different groups.

### Dates and playing hours

Open “Dates and playing hours” in the tournament form. You do not have to schedule anything: registration can open immediately, with you closing it and starting the tournament later.

- Registration opening — immediately after publication, at a chosen time, or only when you open it yourself.
- Registration closing — an optional time after which no one else can sign up. Closing registration does not itself start the tournament.
- Tournament start — an optional scheduled start. Starting also closes registration.
- Final deadline — no new matches can start after this date. Games already in progress may finish; reaching the deadline does not settle matches or award forfeits.
- Playing hours — an optional daily window, for example 18:00–22:00. Choose the start and end times and a time zone. An end earlier than the start means the following day, as in 22:00–02:00. The window limits starting matches; games already underway can continue. The chosen zone uses a fixed UTC offset and does not change automatically for daylight saving time.

Tab to a date field to set it. Left and Right select the year, month, day, hour or minute; Up and Down change that part's value. Times are shown in your computer's local time zone.

Confirm the dates to return to the tournament form, then publish or save your changes to apply them. Scheduled dates can be combined with manual control: for example, open registration immediately and schedule only the start. The tournament finishes when its required matches are decided, not simply when the final deadline arrives.

You can return to a game in progress through the table list, even outside playing hours or after the tournament deadline. Those limits apply to starting new matches.

### Organiser controls

Open your tournament and choose “Manage tournament”. Before the start, you can:

- edit the name, competition settings and dates;
- open or close registration;
- choose “Start tournament” instead of waiting for a scheduled start.

To settle a forfeit, select an unresolved fixture in “Tournament matches” and use Ctrl+F or “Award forfeit” in its context menu. This action cannot interrupt a game in progress. Disconnections during play use the five-minute return allowance described above.

For a duel, choose the losing side. With more participants, set their places on one list and mark those losing by forfeit. A team has one row. Shared places are allowed, such as 1, 1, 3. Supported games also offer small-point fields with suggested values that you can edit.

“Review result” shows places, calculated tournament points and any supported small points. Each side marked as losing by forfeit gets zero tournament points. The separate “Award zero points to everyone” option records no winner, draw or small points; neither side advances from that knockout pairing. Only “Confirm result” saves the decision. If the match changes, review a new preview.

You can also cancel an unfinished tournament. This calls off the whole competition, not a single invitation. Missing a deadline does not award a forfeit.

### When a change is not confirmed

Tournaments need server access. If registration, publication or another action is not confirmed, do not immediately assume it failed. Refresh the view first.

On the tournament list, open the context menu and choose “Check pending changes”. Select an action with the arrow keys, press Enter for its details and use the check button to find out whether it was accepted. This checks the existing action rather than sending it again. Once the outcome is known, return to the tournament and check its current state before trying again.

Thank you to guliwer for the idea and implementation of tournaments!

## Helping improve the program

A special test package may include a Developer category in Deathmatch settings,
opened with Ctrl+P at a Deathmatch table. Only the host of a test table sees it,
before a match starts or after it ends. It sets starting main and seasonal levels
and can unlock all professions for everyone in the next match. Save updates the
existing table and remembers the choices for future tables; Cancel discards them. ELTEN developer mode is not
required. Ordinary releases do not include these tools. A package with them is
built only at the maintainer's explicit request.

In Deathmatch, Ctrl+P → Advanced options lets you adjust keyboard turning:
the short-press angle, the delay before continuous turning, initial and maximum
speed, and acceleration time. These settings apply only to you. Aim assistance
stops keyboard turning for up to 300 ms when you acquire a target. If you keep holding
the arrow, turning then resumes. Losing the target ends the pause sooner.
A jump in place neither interrupts nor extends a pause already in progress,
and landing does not start it again.
Assistance does not follow a moving opponent. Reloading with Shift does not
interrupt movement or turning already in progress. A jumping opponent remains
audible on the radar, but does not produce the exact target-lock cue.

When adding a computer in Deathmatch, you can choose
“Training (dodges without attacking)”. This bot finds a human opponent,
dodges their aim and occasionally jumps, but never attacks.
The other difficulty levels still select ordinary bots. Add a computer with
Ctrl+O or the table menu before starting the match.

If the table's creator cannot access Deathmatch XP tables, or this game version
has not yet been connected to them, the developer-tools edition creates a test
table. The program explains this when creating or joining it. Without table
access, an edition without these tools blocks Deathmatch, including joining
a test table. With table access, you may join a test table without the tools. Test XP
lasts for that match and never changes real XP or rankings. Without extra settings,
everyone starts at main and seasonal level 1, with no profession override.
G reads your progress from the game field. Ordinary tables require XP-table
access. A connection error asks you to retry; it does not change the match mode.

### Reporting bugs and suggestions

You can send feedback in the program's ELTEN group or through [GitHub issues](https://github.com/papierek1997/elten-game-room/issues). For a bug report, the most useful details are:

- the Power Games version and build number, and the ELTEN version;
- the game and selected variant;
- a short description of what you did, what happened and what you expected;
- whether the participants were people, bots or spectators;
- the relevant log excerpt if an exception or connection error occurred.

Remove private information from logs before posting them.

### Reporting errors in questions

In Quiz, Duck Racing and Cash Auction, Ctrl+B marks the current question and Ctrl+Shift+B marks the previous one. Neither shortcut opens a form, so you can keep playing. After leaving the table, choose Yes when asked whether you want to send reports, describe each problem and press Send. The form also shows the correct answer according to the set. The question and its answers are included automatically. Choosing No discards the marks; reports are not saved as drafts.

### Your own question sets

Open “Create your own quiz question sets” in the main menu to see your drafts.
Ctrl+N creates a new set or prepares questions for a set already in the game.

For your own set, enter a name, language and optional description, then choose
“Save”. To add questions to an existing set, choose its language and press
Enter, then select the set in the next window.

Press Enter on a saved draft. If the set has no categories yet, choose “Add a
category” first. You can also create more categories as you write a question.
Choose “Add a new category” at the end of the category list. The form keeps your
question and selects the new category.

The draft menu offers these commands:

- “Add a question” — enter the question, the correct answer in the first field
  (A) and three wrong answers in B, C and D. Select a category.
  The source and editorial note are optional.
- “Browse questions” — Enter edits the selected question, Ctrl+N adds one,
  and Delete removes the selection after confirmation.
- “Add a category” — create a category to assign to questions.
- “Delete draft” — remove the entire draft after confirmation.
- “Send to the author” — submit all questions in the draft to papierek.

The first answer is correct in the creator form; during a game,
the answers appear in a different order.

“Save” keeps your work as a draft, including unfinished questions.
Return to it later, even on another computer using the same account.
The context menu lets you edit a new set's details or remove questions
and drafts. Delete on the draft list removes the selected draft after
confirmation. A damaged draft is marked without blocking the others
and can also be deleted.

When ready, choose “Send to the author”. If anything is missing, the program
identifies the question number and fields to complete.
Sending submits a proposal for review; it does not add the questions
to the game immediately. A successful send removes the draft from your list.
If sending fails, it stays available so you can continue or try again.

### For developers and translators

To contribute code, translations or games, start with the
[contribution guidelines](https://github.com/papierek1997/elten-game-room/blob/main/CONTRIBUTING.md)
and [documentation index](https://github.com/papierek1997/elten-game-room/blob/main/docs/INDEX.md).
They lead to guides for the interface, tests, translations, rulebooks
and packaging. Contributor documentation is in English;
you do not need development tools to play.

## Authors and licence

papierek leads the project, with help from game authors, translators,
developers and testers. Individual contributions are acknowledged
in the changelog and component documentation.

Axel Pong is not an original project by papierek. It was originally called Dragon-Pong, then improved by Axel and balteam, and finally ported to ELTEN with their permission.

Power Games code is released under the GNU General Public License version 3. The full text is in [LICENSE](https://github.com/papierek1997/elten-game-room/blob/main/LICENSE). Sounds, questions and other material may have separate terms of use; their origins and licence information are documented in [THIRD_PARTY_NOTICES.md](https://github.com/papierek1997/elten-game-room/blob/main/THIRD_PARTY_NOTICES.md).
