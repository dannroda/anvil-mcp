<img src="docs/images/banner-es.svg" alt="AnvilMcp: las herramientas del editor de Godot para cualquier agente MCP" width="100%">

[English](README.md) · **Español**

AnvilMcp es un plugin del editor de Godot 4 que corre el servidor MCP `godot`: le da a cualquier agente que hable [MCP](https://modelcontextprotocol.io) las herramientas del propio editor. Con ellas, un agente puede leer y editar escenas y scripts (cada cambio es un paso de deshacer), correr el juego con input simulado y mirar los frames capturados, leer los errores, correr tests y regresiones de playtest, depurar con breakpoints, importar modelos 3D, hornear y exportar.

Funciona con cualquier agente MCP: Claude Code, Google Antigravity u otros. [ForgeAgent](https://github.com/dannroda/forge-agent), el dock de agentes para el editor de Godot, está hecho sobre AnvilMcp y lo necesita.

- **Todas las tools `godot.*`:** [docs/Herramientas-del-editor.md](docs/Herramientas-del-editor.md).
- **Conectar un agente:** [CONNECT.md](CONNECT.md). En el editor, **Project → Tools → AnvilMcp: setup agents & doctor…** registra el server en los agentes que encuentra y prueba la conexión.
- Las tools que solo leen corren enseguida. Las demás preguntan en un diálogo del editor, o corren sin preguntar en modo **Auto** (**Project → Tools → AnvilMcp: toggle external agents Auto mode**).
- Solo del editor: nada del plugin llega a un juego exportado.

## Instalación

1. Bajá `anvil-mcp-vX.Y.Z.zip` de [Releases](https://github.com/dannroda/anvil-mcp/releases).
2. Descomprimilo en tu proyecto, de modo que `addons/anvil_mcp/` quede dentro de su carpeta `addons/`.
3. Habilitá **AnvilMcp** en **Project → Project Settings → Plugins**.

Con [godot-manager](https://github.com/dannroda/godot-manager): `godot-manager plugins add github:dannroda/anvil-mcp`.

Necesita Godot 4.7 o más nuevo.

## Desarrollo

Este repositorio es el contenido de `addons/anvil_mcp/`, con la librería que comparte con ForgeAgent (`common/`). Se desarrolla y se prueba dentro del repositorio [forge-agent](https://github.com/dannroda/forge-agent), donde es un submódulo en `addons/anvil_mcp`. Un release (**Actions → Release → Run workflow**) arma `anvil-mcp-vX.Y.Z.zip` con los cambios de [CHANGELOG.md](CHANGELOG.md).

Licencia: [MIT](LICENSE).
