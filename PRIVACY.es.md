# Privacidad y uso de datos

[English](PRIVACY.md) · **Español**

AnvilMcp es un addon del editor. No tiene servidor, cuenta ni telemetría. Le da al agente que conectes las tools `godot.*` del editor; lo que el agente lee con ellas lo manda a su proveedor, con las condiciones de ese proveedor.

## Qué recibe el agente

Con las tools, el agente puede leer las escenas, scripts y ajustes del proyecto, los errores del editor y del juego, el panel Output y frames del editor o del juego corriendo. Cada tool que cambia algo pregunta antes en modo **Ask** (el indicador `● MCP` en la barra inferior del editor).

## El server MCP

Escucha solo en `127.0.0.1`, con un token, así que otras computadoras no llegan a él. El token para agentes fuera del editor se guarda en `user://anvil_mcp/external_token`. Los agentes que usan MCP por stdio corren un shim chico que el editor instala en su carpeta de datos.

**Proyecto → Herramientas → AnvilMcp: setup agents & doctor…** escribe una entrada `godot` en la configuración MCP de los agentes que elijas (`~/.claude.json`, `.cursor/mcp.json`, el `config.toml` de Codex…). Solo cuando lo pedís, y sin claves.

## Conexiones que hace por su cuenta

| Cuándo | Adónde | Qué manda |
|---|---|---|
| El agente usa `asset_search`, `asset_details` o `asset_install` | `store.godotengine.org` | La búsqueda y tu versión de Godot; instalar baja el asset. |

Nada más: no busca actualizaciones ni manda analíticas.

## Qué nunca hace

- Nunca manda analíticas ni datos de uso.
- Nada del addon termina en un juego exportado.

## Borrar tus datos

Borrá `user://anvil_mcp/` y la entrada `godot` de la configuración MCP de tus agentes.

[ForgeAgent](https://github.com/dannroda/forge-agent), el dock del agente que usa AnvilMcp, tiene su propia [página de privacidad](https://github.com/dannroda/forge-agent/blob/main/PRIVACY.es.md).
