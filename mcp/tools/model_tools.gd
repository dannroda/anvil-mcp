@tool
extends RefCounted
## import_model (m11-85): trae un modelo exportado (de Blender u otro programa) al proyecto sin la
## shell. Lo valida antes de copiar (model_validator.gd: glTF 2.0 acotado, sin URIs afuera ni
## extensiones requeridas), lo copia como copy_file, espera el reimport y devuelve lo que importó:
## nodos, mallas, materiales, animaciones y el AABB del modelo instanciado. Los errores del import
## los suma el registro (errores nuevos desde el inicio de la llamada).
## .fbx queda afuera por ahora: en 4.7 lo importa ufbx y se puede sumar después.
## preview_model (m11-87): el modelo en un mundo propio fuera de pantalla, con luz y entorno neutros,
## visto desde 1 a 8 ángulos alrededor de su caja (las mismas órbitas que capture_editor_viewport).

const ProtectedPaths := preload("res://addons/anvil_mcp/common/core/protected_paths.gd")
const EditorAccess := preload("../editor_access.gd")

const McpTool := preload("res://addons/anvil_mcp/common/mcp/mcp_tool.gd")
const WriteTargets := preload("../write_targets.gd")
const ToolGroups := preload("res://addons/anvil_mcp/common/mcp/tool_groups.gd")
const FileTools := preload("file_tools.gd")
const ModelValidator := preload("../model_validator.gd")
const CameraViews := preload("res://addons/anvil_mcp/common/playtest/runtime/camera_views.gd")
const ModelPreview := preload("res://addons/anvil_mcp/common/mcp/model_preview.gd")

const EXTENSIONS: PackedStringArray = ["glb", "gltf"]
## Segundos que se espera el reimport antes de devolver igual (el import sigue en el editor).
const IMPORT_TIMEOUT_S := 120.0
## El import puede no avisar con resources_reimported (archivo nuevo): pasado esto, alcanza con que
## el .import esté escrito y el editor no esté escaneando ni importando.
const SETTLE_S := 0.5


## Callable(abs_path: String): un archivo del proyecto cambió en disco.
var on_file_written: Callable

var _files := FileTools.new()


func tools() -> Array:
	var tool := McpTool.create("import_model", ToolGroups.GROUP_EDIT_FILES,
		"Imports a 3D model (.glb, or .gltf with its .bin and textures next to it) into the project, e.g. a Blender export. Validates it first (glTF 2.0, at most 16 MB, no files outside its folder, no data: URIs, no required extensions, bounded node/mesh/accessor counts), copies it as a new resource, waits for the editor to import it and returns the nodes, meshes, materials, skins, animation names and the bounding box of the imported scene, plus any import errors. `replace: true` overwrites a model already in the project in place (it keeps its uid, so the scenes that use it update) and asks the user first. .fbx is not supported: export glTF Binary (.glb).",
		{
			"from": {"type": "string", "description": "Absolute path of the exported file, or a res:// path"},
			"to": {"type": "string", "description": "res:// folder, or res:// file path with the same extension"},
			"replace": {"type": "boolean", "description": "Overwrite the model at `to` (default false)"},
		},
		["from", "to"], _import_model) as McpTool
	# Pisar un modelo que usan otras escenas pregunta (en Construir, One-shot y Auto también). Traerlo
	# de afuera del proyecto no, a diferencia de copy_file: solo entra un glTF/GLB que pasa el
	# validador, así que no puede meter cualquier archivo de la máquina.
	tool.group_resolver = func(args: Dictionary) -> String:
		return ToolGroups.GROUP_SHELL if bool(args.get("replace", false)) else ToolGroups.GROUP_EDIT_FILES
	tool.describer = _describe
	var preview := McpTool.create("preview_model", ToolGroups.GROUP_READ,
		"Renders a 3D model of the project (an imported .glb/.gltf/.blend/.obj, a scene without scripts, or a Mesh resource) on its own, off screen, with neutral light and background, from 1-8 angles orbiting its bounding box (30° up), and returns the views as images. Use it after import_model to check the model before placing it. Nothing in the open scene changes.",
		{
			"path": {"type": "string", "description": "res:// path of the model"},
			"angles": {"type": "integer", "minimum": 1, "maximum": CameraViews.MAX_ANGLES, "description": "How many views around it (default %d)" % ModelPreview.PREVIEW_DEFAULT_ANGLES},
			"distance": {"type": "number", "description": "Orbit distance (default: far enough to fit it)"},
		},
		["path"], _preview_model)
	var capture := McpTool.create("capture_scene", ToolGroups.GROUP_READ,
		"Renders any 2D, UI or 3D scene of the project off screen in its own SubViewport, with scripts stripped on the in-memory instance so no gameplay _ready() or @tool runs and the saved scene is never touched. Supports focusing specific nodes (`focus`), hiding nodes (`hide`), choosing the best 3D angle among candidates (`angles`), and composing multiple views into a contact sheet (`sheet`). Returns warnings if framing looks poor instead of hiding the image.",
		{
			"path": {"type": "string", "description": "res:// path of the .tscn/.scn scene"},
			"focus": {"type": "array", "items": {"type": "string"}, "description": "Node paths or names to frame"},
			"hide": {"type": "array", "items": {"type": "string"}, "description": "Node paths or names to hide in the capture"},
			"angles": {"type": "integer", "minimum": 1, "maximum": CameraViews.MAX_ANGLES, "description": "Candidate/orbit views in 3D (default %d)" % ModelPreview.PREVIEW_DEFAULT_ANGLES},
			"distance": {"type": "number", "description": "Orbit distance in 3D (default: fit bounding box)"},
			"sheet": {"type": "boolean", "description": "Compose multiple 3D views into a single contact sheet image"},
			"size": {"type": "array", "items": {"type": "integer"}, "description": "Capture cell size [width, height] (default [640, 480])"},
		},
		["path"], _capture_scene)
	return WriteTargets.declare([tool, preview, capture], {
		"import_model": func(args: Dictionary) -> PackedStringArray: return WriteTargets.keys(args, ["to"]),
	})


## Lo que se ve en el pedido de permiso: de dónde a dónde, y al reemplazar, quién lo usa.
func _describe(args: Dictionary) -> String:
	var plan := plan_import(args)
	if plan.has("error"):
		return "Import %s → %s" % [args.get("from", ""), args.get("to", "")]
	var text := "Import %s → %s" % [plan.source, plan.target]
	if plan.replace:
		var users := FileTools.references_to(plan.target, {}).keys()
		text = "Replace %s with %s" % [plan.target, plan.source]
		if not users.is_empty():
			users.sort()
			text += "\nUsed by: " + ", ".join(users.slice(0, FileTools.REFERENCE_LIST_LIMIT))
	return text


## Revisa los argumentos sin tocar nada: {source (absoluta), target (res://), replace, validation,
## copies: [[origen absoluto, destino res://]]} o {error}. Sin editor: los tests lo usan directo.
func plan_import(args: Dictionary) -> Dictionary:
	var raw_from := str(args.get("from", "")).strip_edges()
	var raw_to := str(args.get("to", "")).strip_edges()
	var replace := bool(args.get("replace", false))
	if raw_from.is_empty() or raw_to.is_empty():
		return {"error": "Both `from` and `to` are required."}
	var source := ProjectSettings.globalize_path(raw_from) if raw_from.begins_with("res://") else raw_from
	var extension := source.get_extension().to_lower()
	if extension == "fbx":
		return {"error": "import_model does not take .fbx yet: export glTF Binary (.glb) instead (in Blender: File > Export > glTF 2.0, Format: glTF Binary)."}
	if not extension in EXTENSIONS:
		return {"error": "import_model takes a .glb, or a .gltf with its files next to it."}
	if not source.is_absolute_path() or not FileAccess.file_exists(source):
		return {"error": "%s does not exist (use an absolute path or res://)." % raw_from}
	var to := FileTools._normalize(raw_to)
	var target := to if to.get_extension().to_lower() in EXTENSIONS else to.path_join(source.get_file())
	if target.get_extension().to_lower() != extension:
		return {"error": "%s and %s must have the same extension." % [raw_from, target]}
	var exists := FileAccess.file_exists(target)
	if exists and not replace:
		var users := FileTools.references_to(target, {}).keys()
		var used := " It is used by %s." % ", ".join(users.slice(0, FileTools.REFERENCE_LIST_LIMIT)) if not users.is_empty() else ""
		return {"error": "%s already exists.%s Pass replace: true to overwrite it in place (it keeps its uid), or pick another `to`." % [target, used]}
	if replace and not exists:
		return {"error": "replace: true needs an existing model at %s." % target}
	if ProjectSettings.globalize_path(target) == source:
		return {"error": "%s is already that file." % target}
	var refused := _import_script(source)
	if refused.is_empty() and exists:
		refused = _import_script(ProjectSettings.globalize_path(target))
	if not refused.is_empty():
		return {"error": "%s.import runs the import script %s: import_model does not import models with an import script (it would run code on every reimport). Remove it from the import settings first." % [refused[0], refused[1]]}
	var validation := ModelValidator.inspect_file(source)
	if not validation.success:
		return {"error": "%s was not imported: %s" % [raw_from, validation.error]}
	var copies: Array = [[source, target]]
	var folder := source.get_base_dir()
	for file: String in validation.get("files", PackedStringArray()):
		copies.append([file, target.get_base_dir().path_join(file.trim_prefix(folder + "/"))])
	for pair: Array in copies:
		var invalid := _check(pair[1], replace)
		if not invalid.is_empty():
			return {"error": invalid}
	return {"source": source, "target": target, "replace": replace, "validation": validation, "copies": copies}


func _import_model(args: Dictionary) -> Dictionary:
	var plan := plan_import(args)
	if plan.has("error"):
		return McpTool.error(plan.error)
	var started := Time.get_unix_time_from_system()
	for pair: Array in plan.copies:
		var target := ProjectSettings.globalize_path(pair[1])
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		var error := DirAccess.copy_absolute(pair[0], target)
		if error != OK:
			return McpTool.error("Could not copy %s: %s." % [pair[0], error_string(error)])
		if on_file_written.is_valid():
			on_file_written.call(target)
	var imported: bool = await _wait_for_import(plan.target, started)
	var summary: Dictionary = plan.validation.summary
	var lines: PackedStringArray = []
	lines.append("%s %s (%s): %d nodes, %d meshes, %d materials, %d skins, %d images." % [
		"Replaced" if plan.replace else "Imported", plan.target, String.humanize_size(int(summary.bytes)),
		summary.nodes, summary.meshes, summary.materials, summary.skins, summary.images])
	if plan.copies.size() > 1:
		lines.append("Copied with it: " + ", ".join(plan.copies.slice(1).map(func(pair: Array) -> String: return pair[1])))
	if not imported:
		lines.append("The editor has not finished importing it after %d s: wait with editor_wait or check get_errors before using it." % int(IMPORT_TIMEOUT_S))
	else:
		var scene := ResourceLoader.load(plan.target, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
		if scene == null:
			lines.append("The editor imported it, but it does not load as a scene: check get_errors.")
		else:
			var info := scene_info(scene)
			var names: PackedStringArray = info.animations if not info.animations.is_empty() else summary.animations
			lines.append("Animations: %s." % (", ".join(names) if not names.is_empty() else "none"))
			var box: AABB = info.aabb
			lines.append("AABB: position (%.3f, %.3f, %.3f), size (%.3f, %.3f, %.3f)." % [box.position.x, box.position.y, box.position.z, box.size.x, box.size.y, box.size.z])
	if plan.replace:
		var users := FileTools.references_to(plan.target, {}).keys()
		if not users.is_empty():
			users.sort()
			lines.append("Scenes and resources that use it (they get the new version): " + ", ".join(users.slice(0, FileTools.REFERENCE_LIST_LIMIT)))
	for warning: String in extension_warnings():
		lines.append(warning)
	if imported:
		lines.append("Look at it with preview_model (path %s) before placing it in a scene." % plan.target)
	return McpTool.text("\n".join(lines))


## Espera a que el editor importe `target`: el aviso de resources_reimported, o el .import escrito
## después de copiar sin escaneo ni import en curso. false si pasa el tiempo límite.
func _wait_for_import(target: String, started: float) -> bool:
	var filesystem = EditorAccess.editor().get_resource_filesystem()
	var reimported := [false]
	var on_reimported := func(paths: PackedStringArray) -> void:
		if target in paths:
			reimported[0] = true
	filesystem.resources_reimported.connect(on_reimported)
	filesystem.scan()
	var tree := Engine.get_main_loop() as SceneTree
	var begin := Time.get_ticks_msec()
	var done := false
	while not done and Time.get_ticks_msec() - begin < IMPORT_TIMEOUT_S * 1000.0:
		await tree.process_frame
		var settled: bool = Time.get_ticks_msec() - begin > SETTLE_S * 1000.0 and not filesystem.is_scanning() and not filesystem.is_importing()
		done = reimported[0] or (settled and FileAccess.get_modified_time(target + ".import") >= int(started) and ResourceLoader.exists(target))
	filesystem.resources_reimported.disconnect(on_reimported)
	return done


## Animaciones y AABB del modelo instanciado (sin agregarlo al árbol).
static func scene_info(scene: PackedScene) -> Dictionary:
	var root := scene.instantiate()
	var animations: PackedStringArray = []
	var box := AABB()
	var first := true
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var node: Node = item[0]
		var transform: Transform3D = item[1]
		if node is Node3D and node != root:
			transform = transform * (node as Node3D).transform
		if node is AnimationPlayer:
			for name: StringName in (node as AnimationPlayer).get_animation_list():
				if not str(name) in animations:
					animations.append(str(name))
		if node is VisualInstance3D:
			var local := transform * (node as VisualInstance3D).get_aabb()
			box = local if first else box.merge(local)
			first = false
		for child: Node in node.get_children():
			stack.append([child, transform])
	root.free()
	return {"animations": animations, "aabb": box}


## Plugins habilitados que registran una GLTFDocumentExtension: corren código propio en cada import
## de glTF, así que se avisa (no se bloquea: es código del proyecto).
static func extension_warnings() -> PackedStringArray:
	var warnings: PackedStringArray = []
	for config: String in ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray()):
		var folder := config.get_base_dir()
		if ProtectedPaths.in_harness(folder):
			continue
		var scripts: PackedStringArray = []
		FileTools._collect(folder, scripts, true)
		for script: String in scripts:
			if script.get_extension() == "gd" and FileAccess.get_file_as_string(script).contains("register_gltf_document_extension"):
				warnings.append("Note: the enabled plugin %s registers a GLTFDocumentExtension (%s), which runs its own code on every glTF import." % [folder, script])
				break
	return warnings


## [archivo, script] si el .import de `absolute` tiene un import_script, o [].
static func _import_script(absolute: String) -> PackedStringArray:
	var path := absolute + ".import"
	if not FileAccess.file_exists(path):
		return PackedStringArray()
	var in_params := false
	for raw: String in FileAccess.get_file_as_string(path).split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("["):
			in_params = line == "[params]"
			continue
		if in_params and line.begins_with("import_script/path="):
			var script := line.trim_prefix("import_script/path=").strip_edges()
			if script.length() >= 2 and script.begins_with("\"") and script.ends_with("\""):
				script = script.substr(1, script.length() - 2)
			return PackedStringArray([absolute, script]) if not script.is_empty() else PackedStringArray()
	return PackedStringArray()


## "" si se puede escribir en `path` (al reemplazar, existe y se pisa; si no, no tiene que existir).
func _check(path: String, replace: bool) -> String:
	if replace and FileAccess.file_exists(path):
		return _files._check_target(path, true)
	return _files._check_target(path, false)


func _preview_model(args: Dictionary) -> Dictionary:
	var plan := ModelPreview.plan_preview(args)
	if plan.has("error"):
		return McpTool.error(str(plan.error))
	var world := ModelPreview.stage()
	var model := ModelPreview.model_node(plan.resource)
	if model == null:
		world.free()
		return McpTool.error("%s is not a 3D scene (its root is not a Node3D)." % plan.path)
	world.add_child(model)
	var host: Control = EditorAccess.editor().get_base_control()
	host.add_child(world)
	var box := ModelPreview.model_box(model)
	if box.size == Vector3.ZERO:
		world.queue_free()
		return McpTool.error("%s has nothing to draw (no visible meshes)." % plan.path)
	var planned := ModelPreview.preview_views(box, int(plan.angles), float(plan.distance))
	# Una cámara de referencia con near y far a la escala del modelo: CameraViews copia su lente.
	var lens := Camera3D.new()
	lens.fov = 50.0
	lens.near = planned.near
	lens.far = planned.far
	for view: Dictionary in planned.views:
		view["source"] = lens
	var shots: Variant = await CameraViews.render(host, planned, 0, world)
	lens.free()
	world.queue_free()
	if shots is Dictionary:
		return McpTool.error(str(shots.error))
	var content: Array = [{"type": "text", "text": "%s: size (%.3f, %.3f, %.3f) m, center (%.3f, %.3f, %.3f)." % [plan.path, box.size.x, box.size.y, box.size.z, box.get_center().x, box.get_center().y, box.get_center().z]}]
	for shot: Dictionary in shots:
		content.append({"type": "text", "text": "%s (%dx%d)" % [shot.label, ModelPreview.PREVIEW_SIZE.x, ModelPreview.PREVIEW_SIZE.y]})
		content.append({"type": "image", "mimeType": "image/png", "data": Marshalls.raw_to_base64(shot.png)})
	return {"content": content, "isError": false}


func _capture_scene(args: Dictionary) -> Dictionary:
	var path := str(args.get("path", "")).strip_edges()
	if not path.begins_with("res://") or not (path.ends_with(".tscn") or path.ends_with(".scn")):
		return McpTool.error("`path` must be a res://…tscn or res://…scn scene.")
	if not ResourceLoader.exists(path):
		return McpTool.error("%s does not exist or has not been imported yet." % path)
	var resource := ResourceLoader.load(path, "PackedScene")
	if not resource is PackedScene:
		return McpTool.error("%s could not be loaded as a PackedScene." % path)
	var instance := (resource as PackedScene).instantiate()
	if instance == null:
		return McpTool.error("Could not instantiate %s." % path)
	var stripped := ModelPreview.strip_scripts(instance)
	var hide_list: Array = args.get("hide", []) if args.get("hide") is Array else []
	var hidden := ModelPreview.hide_nodes(instance, hide_list) if not hide_list.is_empty() else 0
	var focus_list: Array = args.get("focus", []) if args.get("focus") is Array else []
	var size := ModelPreview.PREVIEW_SIZE
	if args.get("size") is Array and args.size.size() >= 2:
		size = Vector2i(clampi(int(args.size[0]), 128, 1280), clampi(int(args.size[1]), 128, 1280))
	var host: Control = EditorAccess.editor().get_base_control()
	if instance is Node3D:
		return await _capture_scene_3d(host, path, instance as Node3D, focus_list, args, size, stripped, hidden)
	return await _capture_scene_2d(host, path, instance, focus_list, size, stripped, hidden)


func _capture_scene_3d(host: Control, path: String, root: Node3D, focus_list: Array, args: Dictionary, size: Vector2i, stripped: int, hidden: int) -> Dictionary:
	var angles := clampi(int(args.get("angles", ModelPreview.PREVIEW_DEFAULT_ANGLES)), 1, CameraViews.MAX_ANGLES)
	var distance := float(args.get("distance", -1.0))
	var use_sheet := bool(args.get("sheet", false))
	var world := ModelPreview.stage()
	world.size = size
	world.add_child(root)
	host.add_child(world)
	var targets := ModelPreview.find_nodes(root, focus_list) if not focus_list.is_empty() else []
	var box := ModelPreview.box_for_nodes(root, targets)
	var warnings: PackedStringArray = []
	if box.size == Vector3.ZERO:
		warnings.append("No visible 3D meshes found; using origin framing.")
		box = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
	var planned := ModelPreview.preview_views(box, angles, distance)
	var lens := Camera3D.new()
	lens.fov = 50.0
	lens.near = planned.near
	lens.far = planned.far
	var aspect := float(size.x) / maxf(float(size.y), 1.0)
	var best_idx := 0
	var best_score := -1.0
	for i in planned.views.size():
		planned.views[i]["source"] = lens
		var scored := ModelPreview.score_3d_view(planned.views[i].transform, lens.fov, aspect, box)
		planned.views[i]["score"] = scored
		if float(scored.score) > best_score:
			best_score = float(scored.score)
			best_idx = i
	var shots: Variant = await CameraViews.render(host, planned, 0, world)
	lens.free()
	world.queue_free()
	if shots is Dictionary:
		return McpTool.error(str(shots.error))
	var best_warn := str(planned.views[best_idx].score.get("warning", ""))
	if not best_warn.is_empty():
		warnings.append(best_warn)
	var summary := "%s (3D, %d scripts stripped, %d nodes hidden, best view #%d of %d)" % [path, stripped, hidden, best_idx + 1, shots.size()]
	if not warnings.is_empty():
		summary += "\nWarning: " + " ".join(warnings)
	var content: Array = [{"type": "text", "text": summary}]
	if use_sheet and shots.size() > 1:
		var imgs: Array[Image] = []
		var labels: PackedStringArray = []
		for i in shots.size():
			var img := Image.new()
			if img.load_png_from_buffer(shots[i].png) == OK:
				imgs.append(img)
				labels.append("#%d %s" % [i + 1, shots[i].label])
		var sheet := ModelPreview.compose_sheet(imgs, 2)
		if sheet != null:
			content.append({"type": "text", "text": "Sheet (%dx%d): %s" % [sheet.get_width(), sheet.get_height(), " | ".join(labels)]})
			content.append({"type": "image", "mimeType": "image/png", "data": Marshalls.raw_to_base64(sheet.save_png_to_buffer())})
			return {"content": content, "isError": false}
	for shot: Dictionary in shots:
		content.append({"type": "text", "text": "%s (%dx%d)" % [shot.label, size.x, size.y]})
		content.append({"type": "image", "mimeType": "image/png", "data": Marshalls.raw_to_base64(shot.png)})
	return {"content": content, "isError": false}


func _capture_scene_2d(host: Control, path: String, root: Node, focus_list: Array, size: Vector2i, stripped: int, hidden: int) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.name = "CaptureScene2D"
	viewport.size = size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.transparent_bg = false
	var bg := ColorRect.new()
	bg.color = Color(0.14, 0.15, 0.18)
	bg.size = Vector2(size)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(bg)
	viewport.add_child(root)
	host.add_child(viewport)
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	var targets := ModelPreview.find_nodes(root, focus_list) if not focus_list.is_empty() else []
	var rect := ModelPreview.bounds_2d(root, targets)
	var warnings: PackedStringArray = []
	if rect.size == Vector2.ZERO:
		warnings.append("No measurable 2D/UI bounds found; framing origin.")
		rect = Rect2(Vector2.ZERO, Vector2(size))
	var cam := Camera2D.new()
	cam.position = rect.get_center()
	var margin := 1.15
	var zoom_x := float(size.x) / maxf(rect.size.x * margin, 1.0)
	var zoom_y := float(size.y) / maxf(rect.size.y * margin, 1.0)
	var zoom := clampf(minf(zoom_x, zoom_y), 0.05, 8.0)
	cam.zoom = Vector2.ONE * zoom
	viewport.add_child(cam)
	cam.make_current()
	await tree.process_frame
	await tree.process_frame
	var img := viewport.get_texture().get_image()
	viewport.queue_free()
	if img == null or img.is_empty():
		return McpTool.error("Could not read rendered 2D image for %s." % path)
	var summary := "%s (2D, %dx%d, zoom %.2f, %d scripts stripped, %d nodes hidden)" % [path, size.x, size.y, zoom, stripped, hidden]
	if not warnings.is_empty():
		summary += "\nWarning: " + " ".join(warnings)
	return {
		"content": [
			{"type": "text", "text": summary},
			{"type": "image", "mimeType": "image/png", "data": Marshalls.raw_to_base64(img.save_png_to_buffer())},
		],
		"isError": false,
	}
