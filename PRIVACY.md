# Privacy and data use

**English** · [Español](PRIVACY.es.md)

AnvilMcp is an editor addon. It has no server, no account and no telemetry. It gives the agent you connect the `godot.*` editor tools; the agent sends what it reads with them to its provider, under that provider's terms.

## What the agent receives

Through the tools, the agent can read the project's scenes, scripts and settings, the editor and game errors, the Output panel, and frames of the editor or the running game. Each tool that changes something asks first in **Ask** mode (the `● MCP` indicator in the editor's bottom bar).

## The MCP server

It listens only on `127.0.0.1`, with a token, so other computers can't reach it. The token for agents outside the editor is kept in `user://anvil_mcp/external_token`. Agents that use MCP over stdio run a small shim that the editor installs in its data folder.

**Project → Tools → AnvilMcp: setup agents & doctor…** writes a `godot` entry into the MCP configuration of the agents you choose (`~/.claude.json`, `.cursor/mcp.json`, Codex's `config.toml`…). Only when you ask, and it writes no keys.

## Connections it makes itself

| When | Where | What is sent |
|---|---|---|
| The agent uses `asset_search`, `asset_details` or `asset_install` | `store.godotengine.org` | The search and your Godot version; installing downloads the asset. |

Nothing else: no update checks, no analytics.

## What it never does

- It never sends analytics or usage data.
- Nothing from the addon ends up in an exported game.

## Deleting your data

Remove `user://anvil_mcp/`, and the `godot` entry from your agents' MCP configuration.

[ForgeAgent](https://github.com/dannroda/forge-agent), the agent dock built on AnvilMcp, has its own [privacy page](https://github.com/dannroda/forge-agent/blob/main/PRIVACY.md).
