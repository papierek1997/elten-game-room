# Testing and building

For an ordinary contribution, begin with [dependencies and host setup below](#tests-without-elten),
then use [the change-to-test map](TESTING.md#select-checks-from-the-change).
Dictionary reconstruction is needed only when changing those resources;
packaging is a separate, explicitly requested workflow. New games and ordinary
features follow [CONTRIBUTING.md](../CONTRIBUTING.md).

## Reproducing Typoholism dictionaries and braille tables

`tools/data/typing-word-packs.json` pins the Hunspell and wooorm/dictionaries
commits and all source/output hashes. Download `index.aff`, `index.dic` and
`license` from each pinned `en`, `cs`, `es` and `ru` directory. Retain their
original bytes and verify the recorded SHA-256 hashes before rebuilding.
Download the pinned Hunspell source and build the local exporter with a C++17
compiler; in PowerShell, with `g++` on PATH:

```powershell
./tools/build-typing-hunspell.ps1 -Source path/to/hunspell -Output path/to/typing-hunspell-export.exe
ruby test/tooling/check_typing_hunspell_export.rb path/to/typing-hunspell-export.exe
path/to/typing-hunspell-export.exe path/to/en/index.aff path/to/en/index.dic tmp/en-raw.txt
ruby tools/build-typing-word-list.rb en tmp/en-raw.txt path/to/words-en.txt
```

Repeat the last two commands for `cs`, `es` and `ru`. The `.txt` destination is
the complete sorted export, one word per line. Only the generated compressed
Ruby packs and licence/source notices enter the installer. Runtime words retain
the existing 3–12-letter limit. Keep source and full export files in a development
directory, outside release staging.

The build copies the pinned C++ files and headers to a private temporary
directory, adds one explicitly marked `friend` declaration to that copy of
`AffixMgr` and generates a static `hunvisapi.h` there. It leaves the original
headers untouched, even if compilation fails. The exporter enumerates
Hunspell's parsed rules; it does not replace affix
matching, Unicode handling or spelling validation. It handles the pinned
dictionaries' one-prefix/two-suffix model and continuation classes. Arbitrary
compound combinations are not enumerated. `-CompilerFlags` accepts extra
compiler arguments where required by a local toolchain.
The explicit native exporter check requires the newly built executable; it is
not a skipped or stubbed test in the ordinary Ruby suite. It checks refusals
without changing an existing export, successful affix expansion and output-open
failure. Unsupported encoding or `COMPLEXPREFIXES` is rejected before opening
the destination. Export into a development staging file: a write failure after
validation is not an atomic replacement of an earlier full export.

Polish uses the final owner-reviewed list `tools/data/typing-polish-words.txt`.
Do not regenerate it from KWJP or restore excluded words. Rebuild its runtime
pack from that exact source with:

```console
ruby tools/build-typing-polish-words.rb
```

The generator rejects invalid or duplicate entries and updates the runtime
pack and manifest hashes/counts without editing the reviewed source. Its
optional argument selects a separate sorted TXT export; the default is
`tmp/typing-polish-export.txt`. The reviewed list contains 29,987 playable forms.
See `content/mania_pisania_words_SOURCES.md` for the historical corpus selection
and subsequent manual review. The source TXT stays outside the installer.

To refresh the dependency closure of the braille catalogue, use:

```console
ruby tools/build-typing-braille.rb path/to/liblouis-3.39.0/share/liblouis/tables
```

The embedded original Polish tables and native DLLs are preserved byte for byte;
new includes come from that Liblouis release. Polish dictionary compatibility
was explicitly discontinued when adopting KWJP; other packs remain unchanged.
Saved sequences depend on their checksum and ordering. Run the
targeted `test/games/mania_pisania/` tests, the word-pack integrity test and the
binary package language test after rebuilding. The full TXT hashes and the
runtime pack hashes must match the manifest for a reproducibility check.

## Tests without ELTEN

Game-logic tests are standalone Ruby scripts. Application and interface tests
also need Rubyzip, which ELTEN provides at runtime for quiz exports.
Translation-tool tests require GetText:

```console
bundle install --gemfile tools/Gemfile.i18n
gem install rubyzip --version 3.2.2 --no-document
```

Audio asset checks also require working `ffmpeg` and `ffprobe` executables on
`PATH`. CI verifies both tools and retries a failed installation at most three
times before stopping, rather than running tests without their dependencies.

Ruby 4.0 is recommended, matching the current ELTEN environment.
Host-contract tests also require matching host sources (currently ELTEN
3.0.5). Set `ELTEN_HOST_SOURCE` to the directory containing `src/` and `locale/`.
In CI, the host sources are pinned to a specific commit in the test workflow.
The current pin is `f29e82a0c32c66b1eca5e6fa5e5e7b858b61f480` (release 3.0.5).
Use the final release, including its native notification and audio additions.

```console
ruby test/run.rb test/games/tic_tac_toe/rules_test.rb --report tmp/test-results.json
```

The runner executes scripts in separate processes and continues after a failure,
recording each result. The default limit is 180 seconds per script;
it can be changed with `--timeout`. A failure, timeout or unapproved skip
returns a nonzero exit code. A missing required dependency is not a success.
Directories, filenames or file patterns at the end of the command limit
the scope to selected checks, for example `test/games/spades` or
`test/transport/game_sync_test.rb test/transport/transport_test.rb`.
Directories are searched recursively, excluding helpers and fixtures.
The layout of games and shared layers is described in [docs/TESTING.md](TESTING.md).
`--suite models|transport|ui|native|tooling|integration|tournaments` selects one layer;
`--list` shows the scope. Do not combine `--suite` with a manual file list. CI retains
the report even on failure. During the current cleanup, the restriction in
`AGENTS.md` to tests affected by the change remains in force.

## Runtime code generators

```console
ruby tools/compile-rulebooks.rb --check
ruby tools/generate-krowa-nouns.rb --check
ruby test/code_quality_test.rb
```

The complete rulebooks for EN, PL, CS, ES and RU come from
`tools/data/rulebooks/<LANG>/*.json`. The older English-based fallback comes
from `tools/data/rulebooks/*.json`.
The list of owners and outputs comes from
`tools/rulebook_sources.json`. The compiler writes only to
`games/generated/rulebooks/`; it does not replace methods in maintained game code.
Monopoly board profiles are still generated from the current board definitions.
Gettext covers English-based rules; complete language editions are compiled
directly. After changing translated text, follow `docs/TRANSLATIONS.md`.

Both generators' `--check` mode fails on a mismatch
without fixing any files.

### Krowa noun source

The original first 98 178 lines of `tools/data/krowa_nouns.txt` preserved the exact text of
`GameRoomKrowa::NounData::WORDS` from commit `0c86d03`,
without sorting, deduplication or word changes. SHA-256 of the UTF-8 text with LF:
`5e9e97a7681e662e97527a794846f965a0b789e1f47b3c06c5fc8404490d0389`.
The inputs to the old `generate_noun_data.ps1`, mentioned in the
original header, could not be established. This preserves the repository state so that
the Ruby could be reproduced, without reconstructing the former dictionary selection or changing credits and licenses.
The TXT and generator stay outside the installer; the runtime uses the generated Ruby.
Nine entries approved by the project author were appended to the list:
łam, zacios, zaciosy, prosię, silnia, silnie, afro, szmat and ksero.
On 5 October 2026, a further 60 approved entries were appended (34, followed by
another 26), without changing the previous order. That intermediate file had
98 247 rows. The later word contributions added 185 distinct nouns and removed
13 305 duplicate rows while preserving the first occurrence of every old word.
On 29 October 2026, another 12 nouns were appended (the other two submitted
forms were already present), and cytacik, cytaciki, owocek and owocki were
removed at the contributor's request. The 12 November update appended 14
requested nouns and removed 90 existing entries from the exclusion list;
the other 25 distinct excluded headwords were already absent. A further 10
requested nouns brought the total to 85 069. On 29 November 2026, 89 new
entries were appended from a list of 191, bringing the total to 85 158.
On 10 December 2026, 16 nouns were added and `skoda` and `skody` moved to
the historical list, leaving 85 172 active entries.
Daily assignments do not depend on the dictionary index.
Adding a noun does not create a local
definition: explanations are retrieved from SJP on demand through the existing path.

## Interface translations

Edit one PO file per language, such as `locale/PL.po`. After editing, run
`ruby tools/translations.rb compile PL`, followed by
`ruby tools/translations.rb check PL`. MO and the Polish fields in rulebook documents
under the root `tools/data/rulebooks/` directory are generated from PO. Complete
language editions in its `<LANG>/` subdirectories are authored separately.
Edit changelog entries in `lib/game_room_changelog.rb`
and their translations in PO; they are displayed directly by the application.
Word dictionaries, questions and game cards remain separate resources.
Full instructions: `docs/TRANSLATIONS.md`.

Keep the flat `locale/<LANG>.mo` layout: native builders store catalogs
as language records with two-letter codes, and the source-mode runtime
looks for this exact path. PO/POT files are not included in staging.
`test/tooling/locale_build_contract_test.rb` checks both manifests,
staging, and the actual `build-eltenapp.rb` and `build-eltsetup.rb` from
`ELTEN_HOST_SOURCE`, using a temporary application with Power Games' catalogs.
It checks the packages with the native reader and compares the bytes of every MO.
It neither creates a game release nor uses signing keys.
This test also requires `rubyzip` and `zstd-ruby`, as specified in the host's Gemfile;
CI installs versions 3.2.2 and 2.0.6 in the `native` suite.

The manifest in `__app.rb` must retain LF, as specified by `.gitattributes`:
ELTEN 3.0.4's parser does not accept CRLF at the closing `=end Elten3AppInfo`.
On Windows, a restricted token can also cause the builder's absolute
glob to return an empty result. That result is a test failure, not a valid
package; neither the file's existence nor its signature alone counts as verification.

## Running from source

For an integration test, place the application directory so that `__app.rb` is
in ELTEN's development-program directory, for example
`dev_apps/game_platform/`. Run ELTEN from source or in debug mode and
open Power Games from the programs menu.

Use a separate test profile if the test can change table data.
Do not copy the profile, logs or MCP settings into the repository.

## Audio assets and installer staging

The unsigned builder invocation below is for an explicitly requested disposable
fixture or unsigned diagnostic package. The maintainer's normal build requests
require a signed package, including test releases; use [Signed package](#signed-package)
after staging. These commands do not authorize a release, install or publication.

### Default recording format

All effects, voices, loops and music in `Audio/` use **Ogg Opus,
144 kb/s VBR, 48 kHz, 20 ms frames**, audio mode and complexity 10.
Preserve the original mono/stereo channels, volume level, complete recording and metadata.
Do not upmix mono to stereo, remove credits or normalize as an incidental change.

```console
ruby tools/encode_audio.rb C:/originals/new-sound.wav C:/src/elten-game-room/Audio/new-sound.opus
```

The tool requires FFmpeg with libopus and FFprobe in PATH; their
paths can also be passed as the third and fourth arguments. It refuses to overwrite an existing file.
Keep the original outside the package. For the next encoding, use the original,
not a previous lossy conversion. Do not re-encode a valid 144 VBR Opus file.
The asset identifier stays extensionless, for example `new-sound`.

Packaging does not perform conversion: it rejects other formats and files merely
renamed to `.opus`. It checks the Ogg/Opus header; the bitrate and frame size
are ensured by the tool's profile, not the extension. Before accepting recordings,
check decoding through ELTEN's BASS/bassopus, restarts, loops used by
the game, duration, levels and listening quality. Technical checks do not replace listening.

The targeted test `ruby test/tooling/mille_audio_continuity_test.rb` requires FFmpeg
and FFprobe in PATH. It decodes the five distance recordings, Driving Ace, red light,
puncture and puncture protection, extra tank, speed limit,
end of speed limit and wrong-way driving in 1000 Miles. It checks for varying samples,
complete decoding, and quiet beginnings and endings (50 ms windows at least
20 dB below the loudest window). It guards against the return of cut-off engine
loops, but does not assess realism or listening enjoyment.

### Installer staging

Packages are built by the tool from the ELTEN repository, but do not pass
the entire project directory to it. First prepare a new, nonexistent release
directory outside the repository. Example:

```console
ruby C:/src/elten-game-room/tools/stage-release.rb --source C:/src/elten-game-room --destination C:/build/game-room-runtime
ruby C:/src/elten3/tools/build-eltsetup.rb --unsigned C:/build/game-room-runtime C:/build/ELTEN-Game-Room.eltsetup
```

The explicit `--workspace-staging` opt-in instead permits only a new,
direct child directory of `<source>/Workspace/`. `Workspace` itself must already
exist and must not redirect to another directory through a symlink or junction.
Do not specify its root, a nested subdirectory or a location outside
that Workspace, including through an alias from another directory. In a Git repository,
`git check-ignore` must confirm that the entire
`Workspace/` is ignored; the tool does not change `.gitignore`. Example:

```console
ruby tools/stage-release.rb --source D:/Gameroom --destination D:/Gameroom/Workspace/runtime-test --workspace-staging --manifest D:/Gameroom/Workspace/runtime-test-inventory.json
```

The flag requires `--destination`; it is not used with `--check`. Without it,
staging must still be outside the source tree. The checks for canonical paths, a nonexistent
destination, the path-length limit and an inventory outside staging remain in place.
`Workspace` and its supporting materials are not part of the runtime-file inventory
and are not included in the package, including during subsequent staging from the same sources.

The Ruby used for building must have the dependencies required by ELTEN's tool,
particularly `zstd-ruby`. The simplest option is to use the runtime
prepared alongside ELTEN's sources.

## Signed package

Only the release author prepares a signed package:

```console
ruby C:/src/elten3/tools/build-eltsetup.rb --cert C:/private/author.crt.pem --key C:/private/author.key.pem C:/build/game-room-runtime C:/build/ELTEN-Game-Room-signed.eltsetup
```

The certificate and key must remain outside the repository. `.eltsetup` files
are also untracked — distribution takes place through ELTEN's program catalog.

`tools/support/release_files.rb` is the shared release-content list. It retains code,
data, audio, compiled translations, manifests, licenses and source information.
It excludes tests, tools, working documentation, import reports, editorial
materials and source translation catalogs. These files remain in the repository.
The script checks Ruby dependencies, required assets and copy consistency.
The repository's `tools/stage-release.rb` prepares staging and an optional,
deterministic hash inventory as a file next to it:

```console
ruby tools/stage-release.rb --destination C:/build/gr --manifest C:/build/gr-inventory.json
ruby tools/stage-release.rb --source C:/build/gr --manifest C:/build/gr-inventory.json --check
```

Without `--destination`, the tool only checks the sources and creates the specified inventory.
The inventory's parent directory must already exist. The inventory must be outside staging;
the check also accounts for Windows case aliases and the resolved
paths of existing directories. Invalid boundaries are rejected before any write.
The tool does not sign, install or publish the package. The old workspace script
`../tools/build-game-room.ps1` is an external convenience, not a dependency for
reproducing staging. On Windows, the new wrapper limits the staging path to
80 characters. An overly long path can cause
ELTEN's tool to return empty glob results; a valid signature alone does not prove
that the package contains code.
Specify a short subdirectory, not a drive root itself (such as `Z:/`): otherwise, the native builder
may store absolute paths instead of relative names and fail to recognize
translation or sound directories. The final content check rejects such a package.

## Preparing a release

The main `README.md` and the translations in `content/readme/{EN,CS,ES,RU}.md` are
required installer assets. The program reads the appropriate file through
`asset_path`, according to the interface language, when README is selected in the main menu.
Do not create a second copy of the text in code or include all of `docs/`.
The documents are ordinary files next to the code container in `.eltsetup`.

1. Perform checks within the approved scope. For packaging-only changes,
   check `test/tooling/release_files_test.rb` and targeted binary tests,
   including `test/tooling/release_binary_loading_test.rb GOTOWA_PACZKA`. Tests and their
   helpers come from the repository; production code must come from the installer.
2. Change the version number, build and changelog only as instructed by the author.
   Reissuing the same build does not require a new changelog entry.
3. Prepare staging, build the signed package and verify manifests, the runtime,
   the author's signature, the exact file list and each file's consistency with its source.
   Do not hide missing data by loading it from the local repository.
4. Perform targeted loading of the finished package, including on-demand data,
   rules, translations and required sounds. Do not put tests
   in the installer merely to satisfy old assumptions in the tools.
5. Installation, publication and pushing to GitHub require a separate instruction.
