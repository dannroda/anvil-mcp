# Changelog

AnvilMcp's changes. Up to 0.6.7, AnvilMcp was released together with ForgeAgent: those changes are in [ForgeAgent's changelog](https://github.com/dannroda/forge-agent/blob/main/CHANGELOG.md).

## [Unreleased]

## [0.8.3] - 2026-12-24

### Changed

- **Spanish translation** for the new texts of ForgeAgent's settings window and its MCP server list.

## [0.8.2] - 2026-12-23

### Changed

- **Spanish translation** for the new agent selector message in ForgeAgent.

## [0.8.1] - 2026-12-23

### Fixed

- **Closing Godot 4.7 while a command the tools launched was still running could crash it**: the editor freed that command's callbacks after their script and aborted on exit (a Godot bug, fixed in 4.8).
- **A `godot.execute` snippet that saved a scene could crash the editor**: saving a scene made Godot save and reload the snippet's own script while it was running. It also left `execute_N.gd` files in `addons/anvil_mcp/mcp/`, which you can delete.

## [0.8.0] - 2026-12-19

### Added

- **Code execution** (`godot.execute`): the agent sends a short, restricted GDScript snippet that calls the godot tools as functions (`godot.scene_tree({…})`), loops over their results and gets back only what it prints and returns. Each call keeps its own permission. With the new `anvil_mcp/tools/code_mode` setting the tool list has only `godot.execute` and `godot.methods`.
- **`godot.capture_scene`**: renders any 2D, UI or 3D scene off screen in its own `SubViewport` with scripts stripped on the in-memory instance (no gameplay `_ready()` or `@tool` runs, saved scene untouched). Supports `focus`, `hide`, best-angle selection in 3D, contact sheets (`sheet`), and framing warnings without hiding the image.
- **Scene validation in `godot.validate_scripts`**: when `paths` are provided, also instantiates in memory the scenes referencing each `.gd` script (up to 5 per script, 15 total) to catch attach-time errors.
- **Custom test runner auto-detection in `godot.run_tests`**: automatically detects `tests/run_tests.gd`, `test/run_tests.gd`, `tests/run_all.gd`, and `test/run_all.gd`, and accepts an explicit `runner` argument.

### Fixed

- **Nested `EditorProgress` frames in MCP server**: defers MCP dispatch while inside a nested `Main::iteration` frame so tools do not re-enter an in-progress `EditorFileSystem` scan.

## [0.7.0] - 2026-12-14

### Changed

- **AnvilMcp has its own repository**, [dannroda/anvil-mcp](https://github.com/dannroda/anvil-mcp), and its own releases (`anvil-mcp-vX.Y.Z.zip`). The releases from 0.5.0 to 0.6.7 are here too, with the same files.
- **The library shared with ForgeAgent is now inside AnvilMcp**, in `addons/anvil_mcp/common/` (it was `addons/forge_anvil_common/`). Removing AnvilMcp now leaves no stray folder behind. On startup, AnvilMcp deletes the old folder, unless godot-manager tracks it.
