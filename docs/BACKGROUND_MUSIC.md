# Local background music

Settings → Sounds contains two independent local tracks: Power Games background
and in-game background. Each has an enabled checkbox, native file picker and
0–100% volume. Both default to disabled, with no selected file. Settings are
stored only in the current user's `settings.json`, never table options or moves.
Cancel discards edits. The picker verifies a newly selected file; a missing
track stays silent and never prevents saving other settings.

The Sounds page also offers **Download game soundtracks**. The first
interactive launch offers the same optional download once. The decision is
local, and choosing No or cancelling the download still opens Power Games.
If nothing has been downloaded, the same button starts a fresh download. Once
at least one track has been saved, an interrupted download offers both resume
and removal. After installation, the button
becomes **Remove downloaded game soundtracks**. Removing the pack takes effect
immediately, closes any active downloaded stream and makes the download
available again. **Play music in Power Games** defaults to off and controls
music independently of the download. After updating, users with an installed
pack that used to play by default or was explicitly enabled get a one-time
message explaining the change and how to turn music back on. The download
completion message also gives the Settings path and Shift+F7. A selected and
enabled custom in-game file takes priority.
Both use **Game soundtrack volume**. Up increases and Down decreases either
background volume.

Ctrl+F5 and Ctrl+F6 lower and raise **All Power Games sounds**. Shift+F5 and
Shift+F6 adjust **All game background music**. Each press changes its group
by one percentage point. Hold the shortcut to repeat the adjustment. The
live mix updates as the level changes, and releasing the shortcut announces
the final level. The music group defaults to 100% and applies to
downloaded and custom in-game backgrounds and Krowa's music.
The menu background uses its own level and the master
volume. In Settings, shortcut edits follow the form's Save and Cancel actions.

Shift+F7 switches music on or off. Ctrl+F7 mutes or restores all Power
Games sounds, including music. Both switches keep the configured volume levels.
In Settings, Shift+F7 edits the playback checkbox and
Ctrl+F7 edits the mute checkbox. Both changes can be cancelled with Escape.

Typoholism's Survival music gives players an audible deadline for each word.
It plays by default even with background music turned off and has its own
volume in the Typoholism settings. The game sound group and master volume
apply to it. The timer continues when the master mute silences playback.

The native `Sound` decoder handles MP3, WAV, Ogg, Opus, FLAC, AAC/M4A, WMA,
AIFF, tracker formats and MIDI (MID/MIDI/RMI), subject to the host's installed
decoders. The picker filters these common formats. Native MIDI decoding was
also exercised in ELTEN 3.0.5. Unsupported or missing files are reported by the
editor; a later unavailable file is logged once per selection, not retried every
frame. Playback reads local files only.

The versioned download is stored in the user's Power Games data directory.
The worker streams the files over HTTPS, verifies their size and SHA-256
against the runtime manifest, then publishes each verified file by renaming
it. An incomplete pack is silent and a retry reuses verified files. Progress
and cancellation use the host's native task. The source Opus files and
attributions are in `optional/game-music/v1`. That directory is outside the
release staging allowlist. Keep a published pack's filenames and bytes stable
for older clients. A changed pack needs a new directory and matching manifest.

`GameRoomBackgroundMusic` owns one looping native stream for the current
application runtime. Main entry points retain it across forms. Shared forms
also retain it for alternative launches and nested dialogs. The common event
presenter switches to the in-game track after a valid game replay, including a
covered window. Finished games, abort, confirmed departure and screen cleanup
restore the general track; the last application window closes it. Runtime
managed-resource cleanup stops it on reload. Worker/model code never opens
audio or reads controls.

Only one background plays at once. Its volume combines the track's level with
All Power Games sounds; it does not change the global mixer or acquire HRTF
effects. During a game the loop uses the same output gate as the other game
sounds, including muting when the table is covered. It does not restart when
the window is uncovered. A game can suppress the room background for a
particular replay. Typoholism uses this during Survival to let its timed
music play on its own. Duck Racing suspends the background from the
preparation of a Simon, Audio Ball or Axel Pong challenge until it ends.
Existing per-game music retains its own controls.
The lobby and table tracks never replace each other. When the custom table
track is disabled or unset, an enabled downloaded game track can still play.
An enabled custom path that fails to open does not trigger this fallback.
No timer or polling was added for switching.

Checks: `test/ui/background_music_test.rb`, binary option/form regressions and
an MCP live trial of native looping audio, MIDI, volume and both transitions.
