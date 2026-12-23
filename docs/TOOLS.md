# Maintenance tools

The `tools/` directory contains authoring commands and optional diagnostic tools.
It is not part of the runtime or installer. Run commands from the repository root.

| Tool | Purpose |
| --- | --- |
| `translations.rb` | Extract, update, create and compile Gettext catalogs; `check` makes no writes. [Instructions](TRANSLATIONS.md). |
| `compile-rulebooks.rb` | Generate rules from `tools/data/rulebooks/` according to `rulebook_sources.json`; `--check` makes no writes. |
| `generate-krowa-nouns.rb` | Reproduce Krowa nouns from `data/krowa_nouns.txt`; `--check` makes no writes. [Provenance](BUILDING.md#krowa-noun-source). |
| `build-scrabble-dictionaries.rb` | Build Scrabble EN/PL dictionaries in `content/`; argument: source directory containing `wordlist-20210729.txt` and `sjp/slowa.txt`. |
| `build-taboo-cards.rb` | Validate and build Taboo EN/PL cards in `content/` from `content/taboo_editorial.txt`. |
| `build-quiz-pack.rb` | Validate JSON questions and create the specified Quiz set; options in `--help`. |
| `build-typing-polish-words.rb` | Build the Polish typing pack and manifest from the owner-reviewed word list, without rewriting that list. [Procedure](BUILDING.md#reproducing-typoholism-dictionaries-and-braille-tables). |
| `build-typing-hunspell.ps1`, `build-typing-word-list.rb` | Build the pinned native dictionary exporter, then prepare other typing packs from its exports. See the same reconstruction procedure; these are not runtime dependencies. |
| `build-typing-braille.rb` | Rebuild the pinned Liblouis table dependency closure; preserve approved original tables and DLLs. See the same reconstruction procedure. |
| `export-quiz-text.rb` | Readable copies of Quiz questions in `docs/quiz-questions/`; `--check` makes no writes. |
| `encode_audio.rb` | Encode an original recording to Opus; arguments: input, new output, optionally FFmpeg and FFprobe. [Profile](BUILDING.md). |
| `generate-pong-echo.rb` | Generate Pong's echo effect from deterministic PCM to Opus. |
| `prepare-duck-marimba.rb` | Prepare the approved marimba source as a short Duck Racing note; arguments: source, new output, optionally FFmpeg and FFprobe. It refuses to overwrite the output. |
| `prepare-power-empires-audio.rb` | Convert the Power Empires effect bank from a clean SoundRTS checkout at the pinned revision; argument: that checkout. Writes a fresh bank and `bank.json` with source and output SHA-256 under ignored `tmp/power-empires-audio/`, never into `Audio/`. [Provenance](POWER_EMPIRES.md#upstream-soundrts-provenance). |
| `compile-power-empires-layouts.py` | Regenerate `lib/power_empires/original_layouts.rb` and `map_index.rb` from the declarative maps, campaigns, rule files and integer trigonometry tables of a clean SoundRTS checkout at the pinned revision; arguments: checkout, destination `original_layouts.rb`. Executes no upstream code. |
| `stage-release.rb` | The sole staging interface: runtime-file list, dependency verification and SHA-256 snapshot. [Procedure](BUILDING.md). |
| `benchmark-runtime.rb` | Repeatable measurements of CPU, allocations, replay, views and bots. [Methodology](BENCHMARKS.md). |
| `benchmark-power-empires.rb` | Local Power Empires simulation benchmark: eight armies of 32, 128 and 256 troops march and fight on Crossroads; prints p50/p95/max tick and order times as JSON. No CI threshold. |
| `spades.rb` | Train and evaluate Spades bot profiles: `train` or `evaluate`. [Usage](BOT_TRAINING.md). |

`support/` contains libraries shared by these commands and tests.
Quiz, Taboo and Scrabble generators stage their full output sets before
replacement. A later replacement failure restores the previous outputs; if
restoration also fails, the error identifies retained recovery files. This is
single-writer failure recovery, not a multi-file atomic transaction or protection
against power loss. Failed audio publication removes only its own partial output,
so a retry does not require deleting an invalid recording by hand.
`training/` contains full-match simulation, training and strategy comparison
outside the application. Configuration data and licenses stay alongside the tools.
`rulebook_option_chapters.json` maps options to rulebook chapters;
this editorial index is checked by `test/ui/rulebook_authoring_test.rb`.

Tests are run by [test/run.rb](../test/run.rb). Quality and translation-completeness
checks are ordinary tests; the reference-corpus generator is
in `test/fixtures/`. Details: [TESTING.md](TESTING.md).

Historical data-update tools, single-release audits, old comparison strategies
and command aliases have been removed. Their history remains in Git.
Do not rerun the historical question selection.
Changing a generator does not authorize changes to its data or audio.

Optional tools are separate from normal authoring: `duck-racing-lab.rb` is
explicitly loaded into participating source runtimes for manual challenge
selection. `uno_communications/` is an in-memory ordered-relay experiment, not
an available native transport. `tournaments/` contains schema-export and
administrator review-bundle commands; these do not deploy server changes.
None is loaded by the application or included by the release allowlist.
The UNO prototype requires an ordered trusted relay. Intake bounds packet bytes
and sender metadata before buffering, including during recovery; a bound breach
faults that prototype client without advancing its prefix. This is an offline
experiment contract, not a claim about the native ELTEN transport.

Before using a content generator, read the relevant
[question](QUIZ_EDITORIAL.md) or [rulebook](RULES_EDITORIAL.md) template in full.
Generators validate structure and produce outputs; they do not verify facts,
teach the game or establish natural language. Keep the source authoritative,
review the complete changed text separately and check the generated diff.
