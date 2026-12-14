<img src="docs/images/banner-en.svg" alt="AnvilMcp: the Godot editor's tools for any MCP agent" width="100%">

**English** · [Español](README.es.md)

AnvilMcp is a Godot 4 editor plugin that runs the `godot` MCP server: it gives any agent that speaks [MCP](https://modelcontextprotocol.io) the editor's own tools. With them, an agent can read and edit scenes and scripts (each change one undo step), run the game with simulated input and look at captured frames, read errors, run tests and playtest regressions, debug with breakpoints, import 3D models, bake and export.

It works with any MCP agent: Claude Code, Google Antigravity, or others. [ForgeAgent](https://github.com/dannroda/forge-agent), the agent dock for the Godot editor, is built on it and requires it.

- **Every `godot.*` tool:** [docs/Editor-tools.md](docs/Editor-tools.md).
- **Connecting an agent:** [CONNECT.md](CONNECT.md). In the editor, **Project → Tools → AnvilMcp: setup agents & doctor…** registers the server in the agents it finds and checks the connection.
- Tools that only read run right away. The rest ask in an editor dialog, or run without asking in **Auto** mode (**Project → Tools → AnvilMcp: toggle external agents Auto mode**).
- Editor-only: nothing from the plugin ends up in an exported game.

## Install

1. Download `anvil-mcp-vX.Y.Z.zip` from [Releases](https://github.com/dannroda/anvil-mcp/releases).
2. Unzip it into your project, so that `addons/anvil_mcp/` ends up in its `addons/` folder.
3. Enable **AnvilMcp** in **Project → Project Settings → Plugins**.

With [godot-manager](https://github.com/dannroda/godot-manager): `godot-manager plugins add github:dannroda/anvil-mcp`.

It needs Godot 4.7 or newer.

## Development

This repository is the content of `addons/anvil_mcp/`, including the library it shares with ForgeAgent (`common/`). It's developed and tested inside the [forge-agent](https://github.com/dannroda/forge-agent) repository, where it's a submodule at `addons/anvil_mcp`. A release (**Actions → Release → Run workflow**) packages `anvil-mcp-vX.Y.Z.zip` with the changes of [CHANGELOG.md](CHANGELOG.md).

License: [MIT](LICENSE).
