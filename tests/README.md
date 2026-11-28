# Tests

In-game tests using [FactorioTest](https://github.com/GlassBricks/FactorioTest).
They run inside a real Factorio instance, so tile placement rules come from the
actual game rather than mocks.

## Running

Requires Node.js and a local Factorio install. From the repo root, on Windows
(or via `cmd.exe /c` from WSL, since Factorio is a Windows binary):

    npm install
    npm test                      # headless, exits non-zero on failure
    npm run test:watch            # with graphics, re-runs on save
    npx factorio-test run "landfill"   # only tests matching a Lua pattern

The CLI keeps an isolated Factorio data dir in `.factorio-test-data/`
(gitignored) and symlinks this repo into its mods folder.

### Configuration and the Factorio path

Shared settings live in the `"factorio-test"` block of `package.json`.

The CLI only auto-detects Factorio if it is on `PATH` or in the default
install location (`C:\Program Files (x86)\Steam\...` or
`C:\Program Files\Factorio\...` on Windows, `~/.local/share/Steam/...` and
similar on Linux/macOS). Otherwise, do one of the following:

- Add Factorio's `bin/x64` folder to `PATH`.
- Pass the path for one run: `npm test -- --factorio-path "E:/Steam/steamapps/common/Factorio/bin/x64/factorio.exe"`.
- Create a gitignored `factorio-test.json` in the repo root. If this file
  exists, the CLI uses it **instead of** the `package.json` block (the two are
  not merged), so copy the shared settings into it as well:

  ```json
  {
    "modPath": ".",
    "dataDirectory": "./.factorio-test-data",
    "mods": ["space-age"],
    "factorioPath": "E:/Steam/steamapps/common/Factorio/bin/x64/factorio.exe"
  }
  ```

## Versions

- `factorio-test-cli` 3.9+ (and the `factorio-test` mod 3.2+ it downloads)
  need Factorio 2.1.24 or newer. For an older game, use CLI 3.8.0 and add
  `"factorio-test = 3.1.2"` to `mods` in the config.
- The CLI refuses to run if `info.json`'s `factorio_version` doesn't match the
  installed game.

## Writing tests

- Test files are listed in the `factorio-test` block at the bottom of
  `control.lua`. They run in the mod's own Lua state, so they can call its
  global functions directly.
- Drive placement through `pave_area{surface, force, player, area, tile_name}`
  (via `helpers.pave`), not the selection tool: scripts can't simulate a
  player dragging a selection.
- `helpers.create_surface(fill)` makes a fresh surface for each test with
  known tiles, and deletes it afterwards. Paint more terrain with
  `helpers.set_tiles`. Tile placement rules depend on tile and item
  prototypes, not the planet, so no teleporting is needed. Space platform
  surfaces are the exception and need a real platform.
- Assertions use luassert (`assert.are_equal`, `assert.are_same`, ...).
- Use `after_ticks` and `on_tick` for anything asynchronous, like the
  placement queue.

## Releases

`tests/` is included in release zips. `data.lua` and `control.lua` load files
from it whenever the `factorio-test` mod is active, so leaving it out would stop
Floor Placer loading for any player who has `factorio-test` enabled. Without
`factorio-test`, nothing in `tests/` is loaded.
