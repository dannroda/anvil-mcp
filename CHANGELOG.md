# Changelog

AnvilMcp's changes. Up to 0.6.7, AnvilMcp was released together with ForgeAgent: those changes are in [ForgeAgent's changelog](https://github.com/dannroda/forge-agent/blob/main/CHANGELOG.md).

## [Unreleased]

### Added

- **Code execution** (`godot.execute`): the agent sends a short, restricted GDScript snippet that calls the godot tools as functions (`godot.scene_tree({…})`), loops over their results and gets back only what it prints and returns. Each call keeps its own permission. With the new `anvil_mcp/tools/code_mode` setting the tool list has only `godot.execute` and `godot.methods`.

## [0.7.0] - 2026-12-14

### Changed

- **AnvilMcp has its own repository**, [dannroda/anvil-mcp](https://github.com/dannroda/anvil-mcp), and its own releases (`anvil-mcp-vX.Y.Z.zip`). The releases from 0.5.0 to 0.6.7 are here too, with the same files.
- **The library shared with ForgeAgent is now inside AnvilMcp**, in `addons/anvil_mcp/common/` (it was `addons/forge_anvil_common/`). Removing AnvilMcp now leaves no stray folder behind. On startup, AnvilMcp deletes the old folder, unless godot-manager tracks it.
