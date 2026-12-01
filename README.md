# Floor Placer

Place floor and landfill ghosts by dragging a selection.

![Screenshot](https://raw.githubusercontent.com/xaviershay/factorio-mod-floor-placer/main/floor-placer-1.jpg)

Ghosts are only placed where you could place the tile by hand.

Hold Shift while dragging to also place an underlay where the chosen floor can't go directly: landfill on water, ice platform on Aquilo's ocean, foundation on lava, and so on. The most specific underlay you have researched is used.

The picker only shows floors you have researched. Turn on the "Show unresearched tiles" mod setting to show them all, and to use any underlay.

Turn on the "Build floor ghosts from inventory" mod setting to build tile ghosts from your inventory as you walk near them, before you have construction robots. It's off by default.

Toggle, next tile, and previous tile keybinds are available, though are unbound by default.

Tune the performance of placing large areas using the Max Tiles Per Tick mod setting. A higher number will place slower for less UPS impact.

[Demo video.](https://www.youtube.com/watch?v=vprXePljV3E)

## Compatibility

It should "just work" with mods that add other blueprintable tiles, such as Space Exploration.

## TODO

* More use in anger.
* Integrate with undo/redo.
* Make an icon.
* Consider using item icon in selection tool, so it looks similar to placing tiles normally.
* Code cleanup.

## Development

Automated in-game tests live in `tests/`; see `tests/README.md` for how to run
them (`npm install && npm test`).

Running with test mod adds a command `/floor-placer-kit` that creates items and
equipment for the current player to aid testing.

I use the Factorio Modding Tool Kit extension for VSCode, with a custom mod
directory. On windows, link this repo into your mod directory with a symbolic
link (a shortcut won't work):

> Start-Process powershell -Verb runAs # If command doesn't have sufficient privileges
> New-Item -Path $MODDIR\floor-placer -ItemType SymbolicLink -Value $REPODIR

Package and release using the "publish" command provided by FMTK .. though it's
not working for me at the moment (issue:
https://github.com/justarandomgeek/vscode-factoriomod-debug/issues/158).

Release process:

* Bump version number in `info.json`
* Edit `changelog.txt` to taste, including a `Date:` line
* Commit to `main`, then run `bin/tag-release $VERSION`. It checks that
  `info.json` and `changelog.txt` match the version, then pushes `main` and
  pushes an annotated tag for the version. The Publish workflow
  builds the zip with `bin/prepare-release` and uploads it to the mod portal.
  It needs a `FACTORIO_API_KEY` repository secret: an API key with the
  "ModPortal: Upload Mods" usage from https://factorio.com/profile.
* To release by hand instead, run `bin/prepare-release $VERSION` and upload
  the zip to the mod portal.