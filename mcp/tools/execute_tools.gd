@tool
extends RefCounted
## godot.execute: ejecución por código. El agente manda un fragmento de GDScript restringido (ver
## CodeSandbox) que llama a las tools como funciones; los resultados intermedios quedan en el código y
## al modelo vuelve solo lo que imprime y devuelve. Cada tool pasa por ToolRegistry.call_tool con la
## sesión que llamó: misma validación, permiso, guard y log que llamada por su nombre.

const McpTool := preload("res://addons/anvil_mcp/common/mcp/mcp_tool.gd")
const ToolGroups := preload("res://addons/anvil_mcp/common/mcp/tool_groups.gd")
const UntrustedText := preload("res://addons/anvil_mcp/common/mcp/untrusted_text.gd")
const CodeSandbox := preload("res://addons/anvil_mcp/mcp/code_sandbox.gd")

## Bajo res://addons/ para que el código del agente no caiga en los warnings como error del proyecto
## (debug/gdscript/warnings/exclude_addons, activado por defecto). No se escribe a disco.
const SCRIPT_PATH := "res://addons/anvil_mcp/mcp/execute_%d.gd"
const DESCRIPTION := """Runs a short GDScript snippet that calls the godot tools as functions: chain many calls, loop over their results and keep only what matters, without each intermediate result coming back to you. Only what the code prints and returns comes back.
- Call a tool as godot.<tool>({…arguments…}) (no await needed). It returns the tool's text, or the parsed data when that text is JSON. If a tool fails, the run stops there and reports its error; the calls before it stay done (no rollback). Each call asks for its own permission, as when called directly.
- The language is a safe subset of GDScript: var, if/elif/else, for name in (an array, a dictionary's keys, a string, an int or range()), break, continue, return, literals and operators, the methods of String, Array and Dictionary (no lambdas), str, int, float, bool, len, min, max, abs, clamp, round, floor, ceil, sqrt, typeof, JSON.stringify, JSON.parse_string and print. No func, while, match, classes, Godot singletons, load, self or names starting with _.
- Limits per run: %d tool calls and %d loop iterations.
Example:
var found = []
for path in ["res://player.tscn", "res://enemy.tscn"]:
	if godot.scene_tree({"scene": path}).contains("CollisionShape2D"):
		found.append(path)
return found
"""

## `() -> Object`: el ToolRegistry, sin armar un ciclo de referencias.
var registry_provider: Callable
static var _runs: int = 0


## Los errores del script del agente (de compilación y de ejecución), por el Logger del motor.
class CodeErrors:
	extends Logger
	var lock := Mutex.new()
	var path: String = ""
	var lines: PackedStringArray = []
	var fatal := false

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array) -> void:
		if error_type != ERROR_TYPE_SCRIPT or file != path:
			return
		lock.lock()
		lines.append("Line %d: %s" % [line - CodeSandbox.HEADER_LINES, UntrustedText.wrap((rationale if not rationale.is_empty() else code).trim_prefix("Parse Error: "))])
		fatal = true
		lock.unlock()


func tools() -> Array[McpTool]:
	var tool := McpTool.create("execute", ToolGroups.GROUP_READ, DESCRIPTION % [CodeSandbox.MAX_CALLS, CodeSandbox.MAX_ITERATIONS],
		{"code": {"type": "string", "description": "The GDScript snippet: top-level statements, indented with tabs or spaces."}},
		PackedStringArray(["code"]), _execute)
	McpTool.with_hints(tool, {"readOnlyHint": false, "destructiveHint": true, "idempotentHint": false})
	return [McpTool.enveloped(tool, McpTool.ENVELOPE_PARTS)]


func _execute(args: Dictionary) -> Dictionary:
	var registry: Object = registry_provider.call() if registry_provider.is_valid() else null
	if registry == null:
		return McpTool.error("Tool registry is not available.")
	var caller := str(registry.get(&"current_caller"))
	var translated := CodeSandbox.translate(str(args.code))
	if translated.has("error"):
		return McpTool.error("%s Nothing ran." % translated.error)
	_runs += 1
	var script := GDScript.new()
	script.source_code = translated.source
	script.resource_path = SCRIPT_PATH % _runs
	var errors := CodeErrors.new()
	errors.path = script.resource_path
	OS.add_logger(errors)
	if script.reload() != OK:
		OS.remove_logger(errors)
		return McpTool.error("The code does not compile; nothing ran.\n%s" % "\n".join(errors.lines))
	# Al guardar una escena, el editor guarda también los recursos editados con ruta res:// y recarga
	# los scripts que guarda: recargaría este mientras corre, y el editor se cae.
	if Engine.is_editor_hint():
		EditorInterface.set_object_edited(script, false)
	var instance: Object = script.new()
	instance.set(&"_call", func(tool_name: String, tool_args: Dictionary) -> Dictionary:
		return await registry.call(&"call_tool", tool_name, tool_args, caller, true))
	var state := {"done": false, "value": null}
	_drive(instance, state)
	# Un error de ejecución corta run(): el Logger lo ve aunque la corrutina no avise.
	while not state.done and not errors.fatal:
		await (Engine.get_main_loop() as SceneTree).process_frame
	OS.remove_logger(errors)
	return _result(instance, state, errors)


func _drive(instance: Object, state: Dictionary) -> void:
	state.value = await instance.call(&"run")
	state.done = true


func _result(instance: Object, state: Dictionary, errors: CodeErrors) -> Dictionary:
	var output: PackedStringArray = instance.get(&"_printed")
	output = output.duplicate()
	if state.done and state.value != null:
		output.append("Returned: %s" % (state.value if state.value is String else JSON.stringify(state.value)))
	var failed := str(instance.get(&"_failed"))
	var harness: PackedStringArray = []
	harness.append_array(errors.lines)
	if not failed.is_empty():
		harness.append(failed)
	if not harness.is_empty() and int(instance.get(&"_calls")) > 0:
		harness.append("The tool calls that ran before it stay done (no rollback).")
	harness.append_array(instance.get(&"_notes"))
	if output.is_empty() and harness.is_empty():
		harness.append("Done: %d tool call(s); the code printed and returned nothing." % int(instance.get(&"_calls")))
	var content: Array = []
	if not output.is_empty():
		content.append({"type": "text", "text": UntrustedText.wrap("\n".join(output))})
	if not harness.is_empty():
		content.append({"type": "text", "text": "\n".join(harness)})
	content.append_array(instance.get(&"_images"))
	return {"content": content, "isError": errors.fatal or not failed.is_empty()}
