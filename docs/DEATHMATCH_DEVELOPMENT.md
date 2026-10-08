# Parallel Power Games and Deathmatch development

## Two checkouts, one repository

- `main`, in the existing `elten-game-room` directory, is the stable Power Games
  line. It contains no Deathmatch integration. Build ordinary releases there.
- `development/deathmatch`, in `work/power-games-deathmatch`, contains the same
  current base plus the unreleased Deathmatch adaptation and its fixes.
  Develop and test Deathmatch here. Do not publish or merge it into `main`
  until the owner explicitly approves its release.

These are Git worktrees: they share history, but each has its own files, branch
and index. Editing one checkout does not edit the other. Do not switch the
stable checkout to the Deathmatch branch to test it, and do not copy complete
directories between the two as a way to synchronize them.

## Starting a task

Choose the checkout before editing. A normal Power Games change belongs in
`main`; a Deathmatch change belongs here. Keep commits scoped so that an
independent shared-code fix can be transferred without importing the game.

To bring finished stable work into Deathmatch, first commit the intended changes
on both sides and check for a clean working tree. From this checkout:

```console
git merge main
```

Resolve overlaps by retaining the current shared contracts and the Deathmatch
extensions. Run tests for the touched interfaces and Deathmatch paths. Do not
restore the author's entire older Power Games tree.

If a fix discovered here also belongs in stable Power Games, keep that fix in
its own commit and, when requested, cherry-pick just that commit into `main`.
Never merge this branch into `main` merely to obtain a shared fix.

## ELTEN testing and packaging

The development tree intentionally uses the same application UUID. It is a
test edition of Power Games, not a second independent application. Do not load
both source trees into the same ELTEN process. Use a designated test profile
for Deathmatch, leaving the main profile on the stable package unless the user
explicitly requests otherwise. Every participant in a Deathmatch network test
must run the same development revision.

Use private tables for these unreleased trials, so regular Power Games users
are not offered a game that their stable client does not have. This branch
does not create an isolated server namespace or change table protection.

Loading code into memory and installing a package are different operations.
Record the source checkout and commit when either is requested. Do not silently
reuse a loader whose source directory still points at the other checkout.

No test installer has been built as part of this setup. When one is requested,
give the artifact an unmistakable `Deathmatch-TEST` name and a separate output
directory. Do not overwrite a stable installer or publish the test artifact to
the normal update channel. The current version/build remains the stable base
2.0.4.8/247; this does not make the development code a released build.

## Imported scope

The adaptation was supplied against build 244. It has been applied to main
`0493c1f` (build 247), preserving the newer games, quiz changes, menu layout,
chat changes and player documentation. Unrelated Krowa and Thousand refactors
and an old Thousand fixture rewrite were not imported.

The four previously reviewed fixes are retained:

- reliable trigger edges and replaceable held state, without an ever-growing
  queue of automatic-fire messages;
- a 256-door admission budget for custom maps;
- the shared background sound gate for Deathmatch audio;
- life and aim validation before accepting movement sequence numbers.

The author's supplied Polish and English rules are retained without editorial
rewriting. Deathmatch-specific documentation and complete rulebooks in Czech,
Spanish and Russian still need authoring before a multilingual public release.
Existing complete rulebooks for other games are unchanged. Do not hide missing
Deathmatch editions by weakening the all-language rulebook checks.

The author's future work (levels, challenges, seasons and badges, balance,
Partisan shots, experience rules, echo and navigation refinements) is not
implemented by this branch setup. Existing functionality is not a claim that
those plans are finished. Asset redistribution questions in
`THIRD_PARTY_NOTICES.md` also remain a public-release concern.

## Verification boundary

This setup uses targeted local tests of Deathmatch and the touched shared
modules. It is not a live multi-client trial, physical-keyboard test or listening
assessment. Live trials and packaging remain separate tasks. Keep test results
in an ignored directory or outside the repository; retain failures as well as
successful reruns.
