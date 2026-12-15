@tool
extends RefCounted
## Ejecución por código (godot.execute): el agente escribe un subconjunto de GDScript que llama a las
## tools como `godot.<tool>({…})`, y solo lo que imprime y devuelve vuelve al modelo.
##
## `translate` revisa el código token por token contra una whitelist y lo reescribe: cada
## `godot.x(args)` pasa a `(await _t("x", args))` (la tool corre con su validación y su permiso en
## ToolRegistry.call_tool), cada `for` itera sobre una copia con tope (`_it`), `range` y `print` van a
## las de acá. No hay func, while, clases, globales ni self: el código solo llega a datos (String,
## Array, Dictionary, números) y a las tools. El script generado extiende este archivo: sus métodos
## empiezan con `_`, y el código del agente no puede nombrar nada que empiece con `_`.

const GdLexer := preload("res://addons/anvil_mcp/common/completion/local/gd_lexer.gd")
const UntrustedText := preload("res://addons/anvil_mcp/common/mcp/untrusted_text.gd")

## Líneas del script generado antes de la primera del agente.
const HEADER := "extends \"res://addons/anvil_mcp/mcp/code_sandbox.gd\"\n\nfunc run():\n"
const HEADER_LINES := 3
## Topes de una ejecución: llamadas a tools y vueltas de todos los for sumadas.
## shortcut: sin tope de memoria (`s += s` en un for puede agotarla y colgar el editor); si hace falta,
## correr el script en un proceso aparte.
const MAX_CALLS := 200
const MAX_ITERATIONS := 100000
## Tools que no se llaman desde el código.
const FORBIDDEN_TOOLS: PackedStringArray = ["execute", "batch", "run", "restart_editor"]

const KEYWORDS: PackedStringArray = ["var", "if", "elif", "else", "for", "in", "and", "or", "not", "return", "true", "false", "null", "break", "continue", "pass", "is", "as"]
## Funciones globales permitidas; las que tienen reemplazo van a él.
const FUNCTIONS := {"str": "str", "int": "int", "float": "float", "bool": "bool", "len": "len", "abs": "abs", "min": "min", "max": "max",
	"clamp": "clamp", "round": "round", "floor": "floor", "ceil": "ceil", "sqrt": "sqrt", "typeof": "typeof", "range": "_range", "print": "_print"}
## Tipos: solo como constructor `String(x)`, en `is`/`as` o después de `:` en un var.
const TYPES: PackedStringArray = ["int", "float", "bool", "String", "Array", "Dictionary"]
const CONSTANTS: PackedStringArray = ["PI", "TAU", "INF", "NAN"]
## Métodos de String, Array y Dictionary que se pueden llamar. Ninguno toma un Callable ni hace crecer
## un valor de golpe (sin repeat, lpad, resize).
const METHODS: PackedStringArray = [
	"begins_with", "ends_with", "contains", "containsn", "find", "findn", "rfind", "replace", "split", "strip_edges", "to_lower", "to_upper",
	"left", "right", "substr", "length", "is_empty", "get_file", "get_base_dir", "get_extension", "get_basename", "trim_prefix",
	"trim_suffix", "join", "count", "format", "to_int", "to_float", "is_valid_int", "is_valid_float", "lstrip", "rstrip", "capitalize", "get_slice",
	"size", "append", "push_back", "push_front", "has", "erase", "insert", "pop_back", "pop_front", "front", "back", "slice", "sort",
	"reverse", "duplicate", "clear", "append_array", "remove_at", "keys", "values", "get", "merge", "has_all"]
const JSON_METHODS: PackedStringArray = ["stringify", "parse_string"]
const OPERATORS: PackedStringArray = ["(", ")", "[", "]", "{", "}", ",", ":", ".", "=", "==", "!=", "<", ">", "<=", ">=", "+", "-", "*", "/",
	"%", "**", "+=", "-=", "*=", "/=", "%=", ":=", "&&", "||", "!", "&", "|", "^", "~", "<<", ">>", "\\"]
const _STRING_RE := "^(?:[&^]?\"(?:[^\"\\\\\\n]|\\\\.)*\"|[&^]?'(?:[^'\\\\\\n]|\\\\.)*'|\"\"\"[\\s\\S]*\"\"\"|'''[\\s\\S]*''')$"

static var _string_re: RegEx = RegEx.create_from_string(_STRING_RE)
static var _ident_re: RegEx = RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*$")
static var _number_re: RegEx = RegEx.create_from_string("^(?:0[xX][0-9A-Fa-f_]+|0[bB][01_]+|\\d[\\d_]*(?:\\.[\\d_]*)?(?:[eE][+-]?\\d+)?|\\.\\d[\\d_]*)$")


## `{source}` con el script a compilar, o `{error}` con lo que no se permite y su línea.
static func translate(code: String) -> Dictionary:
	var lines := code.replace("\r\n", "\n").dedent().split("\n")
	var unit := GdLexer.spaces_unit(lines)
	var tokens_by_line: Array[PackedStringArray] = []
	var declared: Dictionary = {}
	for line: String in lines:
		var tokens := GdLexer.tokenize_line(line)
		tokens_by_line.append(tokens)
		for i in tokens.size() - 1:
			if tokens[i].strip_edges() in ["var", "for"]:
				declared[tokens[i + 1].strip_edges()] = true
	for name: String in declared:
		if name.begins_with("_") or not _ident_re.search(name) or name in KEYWORDS or FUNCTIONS.has(name) or name in TYPES or name in CONSTANTS or name in ["godot", "JSON"]:
			return {"error": "Line %d: `%s` can't be a variable name (no leading _, keywords or built-in names)." % [_line_of(tokens_by_line, name), name]}
	var out: PackedStringArray = []
	var stack: Array[String] = []  # "(" "[" "{" y "G" (el paréntesis de una llamada a godot.x)
	for number in lines.size():
		var tokens := tokens_by_line[number]
		var continuation := not stack.is_empty() or (number > 0 and lines[number - 1].strip_edges().ends_with("\\"))
		if tokens.is_empty():
			out.append("")
			continue
		var result := _translate_line(tokens, declared, stack, continuation)
		if result.has("error"):
			return {"error": "Line %d: %s" % [number + 1, result.error]}
		var level := 0 if continuation else GdLexer.indent_level(lines[number], unit)
		out.append("\t".repeat(level + 1) + str(result.text))
	if not stack.is_empty():
		return {"error": "Line %d: a bracket is never closed." % lines.size()}
	return {"source": HEADER + "\n".join(out) + "\n\tpass\n"}


static func _line_of(tokens_by_line: Array[PackedStringArray], name: String) -> int:
	for i in tokens_by_line.size():
		for token: String in tokens_by_line[i]:
			if token.strip_edges() == name:
				return i + 1
	return 0


static func _translate_line(raw: PackedStringArray, declared: Dictionary, stack: Array[String], continuation: bool) -> Dictionary:
	var tokens: PackedStringArray = []
	for token: String in raw:
		tokens.append(token.strip_edges(true, false))
	var spaced := func(i: int, text: String) -> String: return (" " if raw[i].begins_with(" ") else "") + text
	var out: PackedStringArray = []
	var for_colon := -1
	if tokens[0] == "for" and not continuation:
		if tokens.size() < 5 or not declared.has(tokens[1]) or tokens[2] != "in":
			return {"error": "write loops as `for name in expression:`."}
		var depth := 0
		for i in range(3, tokens.size()):
			if tokens[i] in ["(", "[", "{"]:
				depth += 1
			elif tokens[i] in [")", "]", "}"]:
				depth -= 1
			elif tokens[i] == ":" and depth == 0:
				for_colon = i
				break
		if for_colon < 4:
			return {"error": "write loops as `for name in expression:`."}
	var i := 0
	while i < tokens.size():
		var token := tokens[i]
		var previous := tokens[i - 1] if i > 0 else ""
		var next := tokens[i + 1] if i + 1 < tokens.size() else ""
		if i == for_colon:
			out.append("):")
			i += 1
			continue
		if _string_re.search(token):
			if i > 0 and _ident_re.search(previous) and not raw[i].begins_with(" "):
				return {"error": "string prefixes like r\"…\" are not allowed."}
			out.append(raw[i])
		elif "\"" in token or "'" in token:
			return {"error": "strings must open and close on the same line."}
		elif _number_re.search(token):
			out.append(raw[i])
		elif _ident_re.search(token):
			if previous == ".":
				if next == "(" and not token in METHODS and not (tokens[i - 2] == "JSON" and token in JSON_METHODS):
					return {"error": "the method `%s` is not allowed here. Allowed: String, Array and Dictionary methods such as %s." % [token, ", ".join(METHODS.slice(0, 12))]}
				out.append(raw[i])
			elif token == "await":
				if next != "godot":
					return {"error": "`await` only goes before godot.<tool>(…), and it isn't needed there."}
			elif token == "godot":
				if next != "." or i + 3 >= tokens.size() or not _ident_re.search(tokens[i + 2]) or tokens[i + 3] != "(":
					return {"error": "call tools as godot.<tool>({…})."}
				out.append(spaced.call(i, "(await _t(\"%s\", " % tokens[i + 2]))
				stack.append("G")
				i += 4
				continue
			elif token == "JSON":
				if next != "." or i + 3 >= tokens.size() or not tokens[i + 2] in JSON_METHODS or tokens[i + 3] != "(":
					return {"error": "JSON only as JSON.stringify(…) or JSON.parse_string(…)."}
				out.append(raw[i])
			elif token in KEYWORDS:
				if token in ["for", "var"] and (i > 0 or continuation):
					return {"error": "`%s` must start the line." % token}
				out.append(raw[i])
				if token == "in" and i == 2 and for_colon > 0:
					out.append(" _it(")
			elif token in TYPES and (previous in ["is", "as", ":"] or next == "("):
				out.append(raw[i])
			elif FUNCTIONS.has(token) and next == "(":
				out.append(spaced.call(i, FUNCTIONS[token]))
			elif token in CONSTANTS:
				out.append(raw[i])
			elif declared.has(token) and next != "(":
				out.append(raw[i])
			else:
				return {"error": "`%s` is not available. The code reaches only its own variables, the godot.<tool>({…}) calls and %s." % [token, ", ".join(PackedStringArray(FUNCTIONS.keys()))]}
		elif token in OPERATORS:
			if token in ["(", "[", "{"]:
				stack.append(token)
			elif token in [")", "]", "}"]:
				if stack.is_empty():
					return {"error": "`%s` closes nothing." % token}
				if stack.pop_back() == "G":
					out.append("))")
					i += 1
					continue
			out.append(raw[i])
		else:
			return {"error": "`%s` is not allowed (no $, @, ; or lambdas)." % token}
		i += 1
	return {"text": "".join(out)}


# --- runtime: lo que hereda el script generado ----------------------------------------------------

## `(tool_name, args) -> Dictionary` resultado MCP (se espera con await).
var _call: Callable
var _calls: int = 0
var _iterations: int = 0
var _printed: PackedStringArray = []
## Lo que el harness dice (las reglas del proyecto de un archivo tocado, el aviso de un loop).
var _notes: PackedStringArray = []
var _images: Array = []
## La primera tool que falló o el tope que se pasó: desde ahí nada más corre.
var _failed: String = ""


func _t(tool_name: String, args: Variant = {}) -> Variant:
	if not _failed.is_empty():
		return null
	if tool_name in FORBIDDEN_TOOLS:
		_failed = "godot.%s can't be called from code." % tool_name
		return null
	if not args is Dictionary:
		_failed = "godot.%s: the argument must be a dictionary {…}." % tool_name
		return null
	_calls += 1
	if _calls > MAX_CALLS:
		_failed = "Stopped: more than %d tool calls in one execute." % MAX_CALLS
		return null
	var result: Dictionary = await _call.call(tool_name, args)
	var texts: PackedStringArray = []
	for block: Variant in result.get("content", []):
		if not block is Dictionary:
			continue
		if block.get("type") == "image":
			_images.append(block)
		elif block.get("_enveloped", false):
			if not str(block.text) in _notes:
				_notes.append(str(block.text))
		elif block.get("type") == "text":
			texts.append(str(block.text))
	# Sin las etiquetas de los sobres: el código lee los datos; execute envuelve entera su salida.
	var nonce := UntrustedText.pending_nonce()
	var text := "\n".join(texts).replace(UntrustedText.OPEN_FORMAT % nonce, "").replace(UntrustedText.CLOSE_FORMAT % nonce, "")
	if result.get("isError", false):
		_failed = "godot.%s failed: %s" % [tool_name, UntrustedText.wrap(text)]
		return null
	var stripped := text.strip_edges()
	if stripped.begins_with("{") or stripped.begins_with("["):
		var parsed: Variant = JSON.parse_string(stripped)
		if parsed != null:
			return parsed
	return text


## Lo que recorre un for: una copia (el código no la puede agrandar mientras itera), con las vueltas a
## la cuenta del tope.
func _it(value: Variant) -> Array:
	var items: Array
	if value is int:
		items = _range(value)
	elif value is Dictionary:
		items = (value as Dictionary).keys()
	elif value is Array:
		items = (value as Array).duplicate()
	elif value is String:
		items = Array((value as String).split(""))
	elif value is PackedStringArray:
		items = Array(value)
	else:
		_failed = _failed if not _failed.is_empty() else "for can't iterate over %s." % type_string(typeof(value))
		return []
	return _charge(items)


func _range(...args: Array) -> Array:
	var bounds := args.map(func(arg: Variant) -> int: return int(arg))
	var start: int = bounds[0] if bounds.size() > 1 else 0
	var stop: int = bounds[1] if bounds.size() > 1 else (bounds[0] if not bounds.is_empty() else 0)
	var step: int = bounds[2] if bounds.size() > 2 else 1
	if step == 0 or bounds.size() > 3:
		_failed = _failed if not _failed.is_empty() else "range takes 1 to 3 arguments and a step other than 0."
		return []
	var count := maxi(0, ceili(float(stop - start) / step))
	if count > MAX_ITERATIONS - _iterations:
		_failed = _failed if not _failed.is_empty() else "Stopped: the loops went over %d iterations." % MAX_ITERATIONS
		return []
	var items: Array = []
	for n in count:
		items.append(start + n * step)
	return items


func _charge(items: Array) -> Array:
	if not _failed.is_empty():
		return []
	_iterations += items.size()
	if _iterations > MAX_ITERATIONS:
		_failed = "Stopped: the loops went over %d iterations." % MAX_ITERATIONS
		return []
	return items


func _print(...args: Array) -> void:
	_printed.append(" ".join(args.map(func(arg: Variant) -> String: return arg if arg is String else JSON.stringify(arg))))
