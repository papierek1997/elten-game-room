# Power Games

Power Games is a collection of games for ELTEN users. You can meet friends at a table, join an open game, watch others play or take on bots in games that support them.

ELTEN reads out cards, boards, scores and events, while sounds help you follow the action. All games share the same tables, chat, history and help, so much of the interface will already feel familiar when you try another title.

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
- [Leaderboards and statistics](#leaderboards-and-statistics)
- [Features you might miss](#features-you-might-miss)
- [Shortcut reference](#shortcut-reference)
- [Helping improve the program](#helping-improve-the-program)
- [Authors and licence](#authors-and-licence)

## Getting started

Stereo headphones are recommended for audio games, where the direction of sound matters.

1. Open Power Games from ELTEN's program list.
2. Select “Create a new table”, choose a game and set its variant. In the same form you can decide whether the table should be private.
3. Invite other players or add bots if the game supports them. For a team game, choose and confirm the teams.
4. Select “Start game”. If you need help, press F1 for the available shortcuts or Ctrl+F1 to read the rules.

You do not have to create your own table. “Join a table” lets you choose a game and browse existing tables. You can also use an invitation or the widget on ELTEN's main screen.
When choosing a game to create or join a table, you will hear a short description after its name.
Opening Power Games again in the same copy of ELTEN takes you back to its existing window instead of starting a second independent instance.

On startup, the program may offer to download a newer version. Declining does not stop you from opening it, but it is worth making sure everyone has an up-to-date version before playing together. You can read about changes in “What's new”.
This is a read-only document with a heading for each version. H moves to the next heading and Shift+H to the previous one. Escape closes the document.

## What you can play

Power Games currently includes 33 games:

- Card games: 3-5-8, 99, 1000 miles, Biblios, Makao, Spades, Poker, Rummy, Thousand, UNO, War and Scientific War.
- Board and strategy games: Ludo, Four in a Row, Tic Tac Toe, Mancala, Monopoly, Reversi, Battleships, Chess and Checkers.
- Dice and dominoes: Cat, head, tail, Dominos, Farkle, Mexican Train and Yahtzee.
- Words and knowledge: Krowa, Categories, Quiz Party, Scrabble and Taboo.
- Audio action games: Axel Pong and Audio Ball.

Many games have several variants. The choices, player counts, bot support and additional settings depend on the game. Detailed rules, scoring and controls are described in the program's “Game rules” section.

1000 miles is a card race using QuentinC rules: reach exactly 1000 miles, attack opponents and remove hazards with the matching cards. Safeties protect you until the round ends. Playing a matching safety immediately after an attack, even outside your turn, is a dirty trick (coup fourré) if the next player has not drawn or played yet. It earns 300 bonus points plus the safety’s 100 points, a replacement card if available and an extra turn with its normal draw. Teammates share mileage, hazards, protection and points, but each has their own hand and turn. You can set the target score (5000 points by default), teams, “Accumulate problems” and “Use discarded cards as a new deck when the current deck runs out”.

With the bot move delay set to 0, the next bot may draw immediately after the attack is presented, before you can react. Set a nonzero bot move delay for more comfortable dirty tricks. No reaction time is guaranteed: the opportunity still ends when the next player draws or plays. The default bot move delay in 1000 miles is 1 second.

Add safety cards is on by default: the standard deck has 106 cards. Turning it off removes Extra tank, Puncture-proof, Right of way and Driving ace, leaving 102 cards without permanent protection or dirty tricks. Existing games without this setting still include safeties. Counterflow cards are added separately. Out of gas and Flat tire are remedied by Gas and Spare tire respectively.

Counterflow is optional and off by default. Add counterflow cards normally adds 4 counterflow attacks and 6 end of counterflow cards, matching the standard speed-limit and end-of-speed-limit counts. These are approved local defaults, not verified QuentinC Playroom deck counts. Existing games retain their explicitly saved counts. Custom deck lets you change both counts separately. The attack works even on a stopped car, independently of speed limits, mechanical hazards and the problem-accumulation setting. While affected, legal 25-, 50-, 75-, 100- and 200-mile cards subtract distance, never below zero; playing one at zero leaves zero. Green-light requirements, blocking hazards, speed limits and the limit of two 200-mile cards per round still apply, including while moving backwards. Driving ace prevents counterflow, removes it and can be used as a dirty trick against it. End of counterflow removes only this effect and requires no extra green light; all other hazards and their requirements remain in force.

Instant repair

Add instant repair cards is optional and off by default. When enabled, it adds two instant repair cards to the standard deck. Custom deck lets you change their count; the switch still decides whether they are included.

After drawing on your normal turn, play an instant repair on your own car or team and choose exactly one problem to remove: a red light, no initial green light, out of gas, a flat tire, an accident, a speed limit or counterflow. One card resolves only the selected problem, even when several problems have accumulated.

Removing a red light or the lack of an initial green light allows driving only if no other problem blocks it. Repairing a fuel, tire or accident problem still requires a green light unless you have Right of way. Other problems remain unchanged. Instant repair is not a safety or an immediate response to an attack: it grants no immunity, extra turn, or 100- or 300-point bonus.

Custom deck

Custom deck allows a separate count for every card type: all five distances, every remedy and hazard, each safety, counterflow, end of counterflow and instant repair. Choose an integer from 0 to 100 for each type. Add safety cards, Add counterflow cards and Add instant repair cards still control inclusion: a disabled group stays out of the deck even if its saved counts are positive. The limit of two 200-mile cards per player or team per round does not change.

The included cards must provide at least six cards per player for the initial deal and allow some points to be scored: include a safety, or distance cards together with a green light, Right of way or instant repair. This does not guarantee that 1000 miles can be reached. Invalid custom decks cannot start. Changing table settings does not rewrite an existing game's deck or replay. Custom deck is off by default; turning it off restores standard counts for new games.

In 1000 miles, the arrow keys browse your hand, Enter plays a card and asks for a target when needed, and Space draws. After drawing, Enter on an unplayable card asks whether to discard it. No or Escape closes that confirmation without discarding or recording a move. J discards the currently selected hand card immediately, without confirmation, even if it is playable. Delete still opens the choice of a card to discard. Z and Shift+Z find playable cards. I reads your car, Shift+I all cars, S scores and T the current turn. F1 opens contextual help and Ctrl+F1 the full rules.

In Taboo, you need to communicate with the other players. You can use an ELTEN conference, another messaging app or play in person.

## Tables and playing together

### Public and private tables

A public table can be found in the table list. A private table does not appear there and is intended for invited players. A table's description includes the game, host, key variant details and game status.

In the table list and widget, you can find out more before joining:

- Ctrl+R reads the selected table's variant and settings.
- Ctrl+W lists its players and spectators.

### Inviting and watching

At a table, Ctrl+I opens invitations to online users, while Ctrl+Shift+I lets you choose someone from your contacts. You can accept invitations through an ELTEN notification, the context menu or Ctrl+J. The last shortcut works throughout Power Games, including the widget.

In games that allow spectators, you can follow a game without taking a player's seat. This is useful both for cheering people on and for learning the rules. Axel Pong spectators can also choose their listening perspective.
Ctrl+Shift+O lets you ask to play or spectate in the next game, where that choice is available.

On the user list, Enter opens ELTEN's usual user menu. From there you can, for example, send a message, add someone to your contacts or call them.

### The host and managing bots and teams

The host prepares the table, starts games and manages the participants. In games with bots, the host can add a computer opponent with Ctrl+O. The bot receives a name and appears on the same list as the other players.

On the user list, the host also has two commands for the selected person:

- Ctrl+M transfers the host role to that person.
- Ctrl+Shift+R replaces a player with a present spectator or a bot, if the game and its current stage allow it.

When the host leaves, another participant can take over the table. In supported games, the program replaces a departing player with a bot so the others can continue.

Teams are selected in a separate window. You can randomise them, change a person's team with Enter or move people with Shift+Up and Shift+Down. Confirming teams returns you to the table; the game only begins when you select “Start game”. You do not have to set up teams again for the next game with the same participants.

Nor do you have to close the table just to play again. The host can end the current game with Ctrl+Q and change the next game's settings with Ctrl+X between games. These commands are also in the table menu.

Many games let you set a turn time limit and a delay for bot moves. The bot delay controls the pace; it does not select a difficulty level. The consequence of running out of time depends on the game's rules and is explained in its help, rather than applying one penalty to every title.

“Leave” and “Close the table for everyone” are different actions. The first means that you leave; the second closes the entire table and is a host command. Simply opening help, a menu or a leave confirmation does not pause play.

## Controls and help

Tab and Shift+Tab move between parts of the window, such as the game area, chat, history and user list. Arrow keys navigate lists or the board; how you make a move depends on the game.

Type a message in the Chat field and press Enter to send it. Each message can contain up to 2000 characters, both before and during a game.

You do not need to learn every shortcut at once:

- F1 shows help for your current location and the actions available there.
- Ctrl+F1 opens the selected game's rules, including its controls.
- Ctrl+R reminds you of your table's variant and settings.
- The context menu provides table-related actions.
- Ctrl+F4 reads connection latency, distinguishing HTTP from an available Communications or P2P connection.

You can read the rules before creating a table. They have chapters and a table of contents linking to each section. Game shortcuts appear in a separate list, with one item per shortcut.
In the rules text, H and Shift+H move between headings, K and Shift+K between links, and Enter on a contents link takes you to the chapter.

Some games also have personal settings under Ctrl+P, available in the table menu. These include Axel Pong, Audio Ball and Krowa. They control your own experience and are separate from the shared variant chosen by the host.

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

The Power Games widget on ELTEN's main screen lets you browse tables without opening the program's main menu first. You can select a table, check its settings or participants and accept an invitation.
Ctrl+N goes straight to the game picker for a new table. R refreshes the list manually. The widget also refreshes when you enter it and every five seconds while you are using it.
Ctrl+O reads a short description of the game at the selected table. You can also choose “Game description” from the widget's context menu.

In Settings → Widget, you can enable the widget, choose which games it shows and restrict the list to tables created by your contacts.

### Your own table creation shortcuts

If you often play with the same settings, save them under one of 30 shortcuts: Ctrl+1 through Ctrl+0, Alt+1 through Alt+0 or Shift+1 through Shift+0.

1. Open Settings → Widget.
2. Tab to the table creation shortcuts list.
3. Select an entry and press Enter. You can also press the shortcut itself to jump straight to it in the list.
4. Choose a game, configure the table and confirm the assignment.

From then on, pressing the shortcut in the widget creates a table with the saved settings. It does not start the game automatically. The assignment is saved immediately, even if you later close the settings window with “Cancel”. Pressing Enter on the entry again lets you change it. You can remove an unwanted assignment through that list's menu.

The widget context menu shows command shortcuts. Assigned presets appear under their configuration names, alongside their shortcuts; unassigned presets are not shown in this menu.

## Notifications

In Settings → Notification settings, choose the games whose new public tables you want to hear about. For example, you can follow just Thousand and Categories, without notices about other games. Optionally, you can restrict these notifications to tables created by your contacts.

Separately, choose whether to show invitations from everyone, only contacts or nobody. Invitations and new table notifications have different sounds. Their descriptions include brief information about the game and its main settings; Ctrl+R gives you the full table settings.

In Settings → Lobby announcements, you separately choose which announcements are read while you are in the program's main window.

## Sounds and playing in the background

You can adjust the volume without leaving the game:

- F2 — quieter.
- F3 — louder.
- Shift+F2 — previous sound group.
- Shift+F3 — next sound group.

Choose all sounds together or separate groups: game sounds, people joining and leaving the table, chat, and invitations and notifications. The same levels are available in Settings → Sounds.

Moving to messages, a conference or another ELTEN window does not pause the game. This matters particularly in action games and when a turn time limit is enabled.

In Settings → General, you can separately choose:

- whether table announcements are spoken outside the table window;
- whether to play your turn signal;
- whether switching to another window should mute all games, only audio games or no games.

Game sounds are not muted by default. Muting them in the background does not replace the separate turn signal setting, nor does it silence chat, invitations or people joining and leaving. Background settings apply both to other parts of ELTEN and to switching to another program.

## Languages

Power Games has its own interface language selection in Settings → General. English, Polish, Czech, Spanish and Russian are available. This does not change the language of ELTEN itself. Restart ELTEN to apply the choice throughout Power Games, including the widget.

The optional “Known languages” list provides fallback translations. If text is missing in the main language, the program can use one of the selected languages and ultimately English.

The interface language and a game's content language are separate choices. The language of questions, cards or a dictionary is selected in the settings of games that offer that option.

## Saved games and history

### Stop now and finish later

In games that support saving, the host can use Ctrl+S to save the game and close the table. The save belongs to the host's account and is stored on the server, so it can also be resumed on another computer.

Use “Saved games” in the main menu to resume. Restoring a save creates a table where you can gather the participants again and continue playing. Not every game can be saved, and not every moment is suitable: the command depends on the game and its current stage.

Once the game resumes, its save is removed from your account. Creating the table and waiting for players does not remove it yet. To stop again, save your current progress with Ctrl+S.

### Revisit a conversation or an earlier move

Table history includes game events, chat and changes at the table. You can read it as ordinary text or use shortcuts:

- Ctrl+Comma — previous entry in the selected category.
- Ctrl+Period — next entry in the selected category.
- Ctrl+Shift+Comma — previous category.
- Ctrl+Shift+Period — next category.
- Ctrl+Home — first entry in the category.
- Ctrl+End — last entry in the category.

Categories let you separate chat from game events or read everything together. The comma and period shortcuts also work while you type a message. In an editable field, Ctrl+Home and Ctrl+End retain their usual text navigation.

Ctrl+Shift+S saves the available table history to a TXT file in a folder you choose. You can use it to keep a conversation or a record of play. This is a text export, not a save you can later resume, and it does not close the table. Remember that the file may contain other participants' messages before sharing it.

## Leaderboards and statistics

“Leaderboards” collects results from games that support them. Krowa offers, among other things, a daily leaderboard and Word Tower results.

“Statistics” shows activity in Power Games, including games started and completed, broken down by game and by playing with people, with bots or alone. You can choose a period, such as the last seven days or all recorded time.

In Power Games' main menu, Ctrl+W opens the overview of people currently at tables, with table and participant counts. This differs from its use in the table list, where it reads the participants at one selected table.

## Features you might miss

### Sorting cards and finding a playable move

In card games that support shared hand sorting:

- Shift+C sorts cards by suit or colour.
- Shift+H sorts cards by rank or value.
- Shift+M restores the order in which you received them.

Using a sorting shortcut again reverses the order.

In supported games, Z and Shift+Z move to the next or previous playable card or tile. If there is just one unambiguous play, the shortcut may make the move immediately where the game permits it. It is therefore not always just a browsing command. This assistance is disabled in some fast UNO variants. F1 in the game area explains the exact behaviour.

### Your own way of reading the board

In Ludo, Ctrl+C switches descriptions between nicknames and colours, while C tells you who plays each colour. In Chess and Checkers, Ctrl+Shift+H rotates the board view; in Checkers, Ctrl+H switches between numbered squares and chess-style coordinates. These choices are remembered locally for future tables and do not change anyone else's view.

### Sound tutorials and move previews

Audio Ball's rules include an audio tutorial where you can listen to the sounds before playing. Ctrl+P also lets you choose an alternative sound pack from Audiodisc. Axel Pong has its own local settings under the same shortcut.

In Scrabble, other participants can see letters being placed and removed before the word is confirmed. Ctrl+P turns local announcements of those changes on or off. They are off by default; you do not need to enable them for everyone at the table.

### Connections in audio games

When creating an Axel Pong or Audio Ball table, you can optionally enable “Full P2P”: direct connections between participants where their networks allow it. The option is off by default. Enabling it reveals the P2P participant limit, which defaults to eight. ELTEN can still use a relay server when a direct connection is unavailable. Ctrl+F4 distinguishes the connections being measured.

## Shortcut reference

This list covers the program's common controls. Use F1 for a specific game's commands. Some actions depend on your role, the game and its current stage. Single-letter shortcuts such as R or Z apply to the indicated list or game area, not to typing messages.

### Help and common controls

- F1 — help for the current location.
- Ctrl+F1 — rules for the game at the table.
- Ctrl+J — accept invitations in Power Games and the widget.
- F2 — lower the selected sound group's volume.
- F3 — raise the selected sound group's volume.
- Shift+F2 — select the previous sound group.
- Shift+F3 — select the next sound group.
- Ctrl+F4 — read connection latency.

### At a table

- Ctrl+R — table variant and settings.
- Ctrl+I — invite an online user.
- Ctrl+Shift+I — invite a contact.
- Ctrl+O — add a bot; for the host, where available.
- Ctrl+Shift+O — choose to play or spectate in the next game.
- Ctrl+P — personal settings or a personal toggle, in games that provide one.
- Ctrl+S — save the game and close the table; for the host, in supported games.
- Ctrl+Shift+S — export table history to TXT without closing the game.
- Ctrl+Q — end the current game without closing the table; for the host.
- Ctrl+X — change settings for the next game; for the host, outside text editing.

### On the table user list

- Enter — ELTEN's user menu for the selected person.
- Ctrl+M — transfer hosting to the selected person; for the host.
- Ctrl+Shift+R — replace the selected player; for the host.

### In the table list and widget

- Ctrl+R — selected table settings before joining.
- Ctrl+W — players and spectators at the selected table.
- Ctrl+O — short description of the selected table's game; in the widget.
- Ctrl+N — create a new table; in the widget.
- R — refresh the widget manually.
- Ctrl+1 through Ctrl+0 — the first ten saved table configurations; in the widget.
- Alt+1 through Alt+0 — the next ten configurations; in the widget.
- Shift+1 through Shift+0 — the final ten configurations; in the widget.

Browsing entries and categories is covered in [the history chapter](#revisit-a-conversation-or-an-earlier-move).
Assigning your own shortcuts is covered in [the widget chapter](#your-own-table-creation-shortcuts).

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

### For developers and translators

To explore the code or add a game, start with the [contribution guidelines](https://github.com/papierek1997/elten-game-room/blob/main/CONTRIBUTING.md) and [documentation index](https://github.com/papierek1997/elten-game-room/blob/main/docs/INDEX.md). The main guides cover:

- [Program architecture](https://github.com/papierek1997/elten-game-room/blob/main/docs/ARCHITECTURE.md).
- [Adding a new game](https://github.com/papierek1997/elten-game-room/blob/main/docs/ADDING_A_GAME.md).
- [Tests and how to run them](https://github.com/papierek1997/elten-game-room/blob/main/docs/TESTING.md).
- [Translations](https://github.com/papierek1997/elten-game-room/blob/main/docs/TRANSLATIONS.md).
- [Building and signing packages](https://github.com/papierek1997/elten-game-room/blob/main/docs/BUILDING.md).

Local tests require Ruby 4.0, the documented dependencies and compatible ELTEN sources. Players using the ready-made package do not need these. New games should use the shared table, chat, history and help mechanisms so players do not have to learn the whole interface again.

## Authors and licence

The project is led by papierek, with contributions from game authors, translators, contributors and people testing each version. Individual contributions are described in the changelog and component documentation.

Axel Pong is not an original project by papierek. It was originally called Dragon-Pong, then improved by Axel and balteam, and finally ported to ELTEN with their permission.

Power Games code is released under the GNU General Public License version 3. The full text is in [LICENSE](https://github.com/papierek1997/elten-game-room/blob/main/LICENSE). Sounds, questions and other material may have separate terms of use; their origins and licence information are documented in [THIRD_PARTY_NOTICES.md](https://github.com/papierek1997/elten-game-room/blob/main/THIRD_PARTY_NOTICES.md).

