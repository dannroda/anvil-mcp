@tool
extends RefCounted
## La vista previa de un modelo 3D: lo que comparten godot.preview_model (AnvilMcp) y la tarjeta 3D del
## chat (ForgeAgent). Solo estáticos.

const CameraViews := preload("../playtest/runtime/camera_views.gd")

## Tamaño de cada vista de preview_model.
const PREVIEW_SIZE := Vector2i(640, 480)
const PREVIEW_DEFAULT_ANGLES := 4
## Distancia al centro en radios del modelo (con fov 50°, el modelo entero entra con margen).
const PREVIEW_RADII := 2.6
const PREVIEW_BACKGROUND := Color(0.32, 0.33, 0.36)


## Revisa lo pedido a preview_model sin dibujar: {path, resource, angles, distance (-1 = la que
## entre)} o {error}. Una escena con scripts no: instanciarla en el editor correría sus @tool.
static func plan_preview(args: Dictionary) -> Dictionary:
	var path := str(args.get("path", "")).strip_edges()
	if not path.begins_with("res://"):
		return {"error": "`path` must be a res:// path of a model in the project."}
	if not ResourceLoader.exists(path):
		return {"error": "%s does not exist or has not been imported yet (wait with editor_wait idle: true)." % path}
	var angles := int(args.get("angles", PREVIEW_DEFAULT_ANGLES))
	if angles < 1 or angles > CameraViews.MAX_ANGLES:
		return {"error": "angles goes from 1 to %d." % CameraViews.MAX_ANGLES}
	var distance := float(args.get("distance", -1.0))
	if args.has("distance") and not (distance > 0.0 and is_finite(distance)):
		return {"error": "distance must be a positive number."}
	var resource := ResourceLoader.load(path)
	if resource is PackedScene:
		var state := (resource as PackedScene).get_state()
		for node in state.get_node_count():
			for property in state.get_node_property_count(node):
				if state.get_node_property_name(node, property) == &"script" and state.get_node_property_value(node, property) != null:
					return {"error": "%s has scripts (node %s): preview_model only shows models. To see a scene, open it and use capture_editor_viewport with angles." % [path, state.get_node_path(node)]}
	elif not resource is Mesh:
		return {"error": "%s is a %s, not a 3D model (a scene or a Mesh)." % [path, resource.get_class() if resource else "file Godot can't load"]}
	return {"path": path, "resource": resource, "angles": angles, "distance": distance}


## Las vistas en órbita alrededor de `box`, para CameraViews.render. `distance` < 0: la que entra.
static func preview_views(box: AABB, angles: int, distance: float) -> Dictionary:
	var center := box.get_center()
	var radius := maxf(box.size.length() / 2.0, 0.001)
	var orbit := distance if distance > 0.0 else radius * PREVIEW_RADII
	var views: Array[Dictionary] = []
	for i in angles:
		var heading := 360.0 * i / angles
		views.append({"label": "angle %d of %d: heading %d°, %d° up, %.2f m from the center" % [i + 1, angles, roundi(heading), roundi(CameraViews.ELEVATION_DEG), orbit],
			"transform": CameraViews.orbit(center, heading, CameraViews.ELEVATION_DEG, orbit)})
	return {"views": views, "three_d": true, "near": maxf(orbit / 1000.0, 0.001), "far": orbit + radius * 4.0}


## El mundo propio de la vista previa: fondo gris, luz ambiente pareja, una luz principal y una de
## relleno. No se dibuja por su cuenta: CameraViews renderiza con cámaras en otro SubViewport que
## comparte este mundo. La tarjeta 3D del chat (m11-89) usa el mismo con su propia cámara.
static func stage() -> SubViewport:
	var stage := SubViewport.new()
	stage.name = "PreviewModelStage"
	stage.own_world_3d = true
	stage.size = PREVIEW_SIZE
	stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = PREVIEW_BACKGROUND
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.75, 0.78)
	environment.ambient_light_energy = 0.3
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	stage.add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	key.light_energy = 0.8
	stage.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, 145.0, 0.0)
	fill.light_energy = 0.25
	stage.add_child(fill)
	return stage


## El nodo que se muestra de un recurso que pasó plan_preview: la escena instanciada o un
## MeshInstance3D con el Mesh. null si la raíz de la escena no es 3D.
static func model_node(resource: Resource) -> Node3D:
	if resource is PackedScene:
		var instance := (resource as PackedScene).instantiate()
		if instance is Node3D:
			return instance
		if instance:
			instance.free()
		return null
	if resource is Mesh:
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = resource
		return mesh_instance
	return null


## La caja de las mallas visibles del modelo, ya en el árbol (en coordenadas del mundo propio).
static func model_box(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var visuals: Array = model.find_children("*", "VisualInstance3D", true, false)
	if model is VisualInstance3D:
		visuals.append(model)
	for node: Node in visuals:
		var visual := node as VisualInstance3D
		if not visual.is_visible_in_tree() or visual is Light3D:
			continue
		var global_box := visual.global_transform * visual.get_aabb()
		box = global_box if first else box.merge(global_box)
		first = false
	return box


## Quita los scripts de una instancia en memoria antes de añadirla al SubViewport: así nunca corre
## _ready() de gameplay ni @tool, y la escena guardada en disco no se toca (m14-11).
static func strip_scripts(root: Node) -> int:
	var stripped := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node.get_script() != null:
			node.set_script(null)
			stripped += 1
		for child: Node in node.get_children():
			stack.append(child)
	return stripped


## Busca nodos dentro de `root` por ruta relativa o nombre.
static func find_nodes(root: Node, refs: Array) -> Array[Node]:
	var found: Array[Node] = []
	for ref: Variant in refs:
		var key := str(ref).strip_edges()
		if key.is_empty():
			continue
		if key == "." or key == root.name:
			if not root in found:
				found.append(root)
			continue
		var node := root.get_node_or_null(NodePath(key))
		if node == null:
			node = root.find_child(key, true, false)
		if node != null and not node in found:
			found.append(node)
	return found


## Oculta en memoria los nodos indicados por ruta o nombre.
static func hide_nodes(root: Node, refs: Array) -> int:
	var hidden := 0
	for node: Node in find_nodes(root, refs):
		if node is CanvasItem or node is Node3D:
			node.set("visible", false)
			hidden += 1
	return hidden


## Caja combinada de un conjunto de nodos 3D (o de todo `root` si `targets` está vacío).
static func box_for_nodes(root: Node3D, targets: Array[Node]) -> AABB:
	if targets.is_empty():
		return model_box(root)
	var box := AABB()
	var first := true
	for target: Node in targets:
		if not target is Node3D:
			continue
		var sub := model_box(target as Node3D)
		if sub.size == Vector3.ZERO:
			var point := (target as Node3D).global_position
			sub = AABB(point - Vector3.ONE * 0.25, Vector3.ONE * 0.5)
		box = sub if first else box.merge(sub)
		first = false
	return box


## Caja 2D/UI aproximada de los nodos visibles de `root` (o de `targets` si no está vacío).
static func bounds_2d(root: Node, targets: Array[Node] = []) -> Rect2:
	var pool: Array[Node] = []
	if targets.is_empty():
		pool.append(root)
		for child: Node in root.find_children("*", "CanvasItem", true, false):
			pool.append(child)
	else:
		for target: Node in targets:
			pool.append(target)
			for child: Node in target.find_children("*", "CanvasItem", true, false):
				pool.append(child)
	var rect := Rect2()
	var first := true
	for node: Node in pool:
		if not node is CanvasItem:
			continue
		var item := node as CanvasItem
		if item.is_inside_tree() and not item.is_visible_in_tree():
			continue
		if not item.visible:
			continue
		var item_rect := _canvas_item_rect(item)
		if item_rect.size == Vector2.ZERO:
			continue
		rect = item_rect if first else rect.merge(item_rect)
		first = false
	return rect


static func _canvas_item_rect(item: CanvasItem) -> Rect2:
	var xform := item.get_global_transform() if item.is_inside_tree() else Transform2D.IDENTITY
	if item is Control:
		var ctrl := item as Control
		var sz := ctrl.size
		if sz == Vector2.ZERO:
			sz = ctrl.custom_minimum_size
		return Rect2(xform.origin, sz.abs())
	if item is Sprite2D:
		var spr := item as Sprite2D
		if spr.texture != null:
			var local := spr.get_rect()
			return xform * local
	if item is Polygon2D:
		var poly := (item as Polygon2D).polygon
		if not poly.is_empty():
			var r := Rect2(xform * poly[0], Vector2.ZERO)
			for p: Vector2 in poly:
				r = r.expand(xform * p)
			return r
	return Rect2()


## Evalúa un ángulo de cámara 3D respecto a una AABB: cuántas esquinas entran en vista y cuánto ocupa.
static func score_3d_view(cam_transform: Transform3D, fov_deg: float, aspect: float, box: AABB) -> Dictionary:
	if box.size == Vector3.ZERO:
		return {"visible_corners": 0, "coverage": 0.0, "score": 0.0, "warning": "Empty bounding box."}
	var inv := cam_transform.affine_inverse()
	var half_y := tan(deg_to_rad(fov_deg) * 0.5)
	var half_x := half_y * maxf(aspect, 0.1)
	var visible := 0
	var min_uv := Vector2(INF, INF)
	var max_uv := Vector2(-INF, -INF)
	for i in 8:
		var corner := box.get_endpoint(i)
		var local := inv * corner
		if local.z >= -0.001:
			continue
		var nx := local.x / (-local.z * half_x)
		var ny := local.y / (-local.z * half_y)
		if absf(nx) <= 1.0 and absf(ny) <= 1.0:
			visible += 1
		var uv := Vector2(clampf(nx * 0.5 + 0.5, 0.0, 1.0), clampf(ny * 0.5 + 0.5, 0.0, 1.0))
		min_uv = Vector2(minf(min_uv.x, uv.x), minf(min_uv.y, uv.y))
		max_uv = Vector2(maxf(max_uv.x, uv.x), maxf(max_uv.y, uv.y))
	var coverage := 0.0
	if max_uv.x > min_uv.x and max_uv.y > min_uv.y:
		coverage = (max_uv.x - min_uv.x) * (max_uv.y - min_uv.y)
	var score := float(visible) / 8.0 * 0.6 + minf(coverage / 0.55, 1.0) * 0.4
	var warning := ""
	if visible < 4 or coverage < 0.06:
		warning = "Framing looks poor (%d/8 corners visible, %.0f%% area)." % [visible, coverage * 100.0]
	return {"visible_corners": visible, "coverage": coverage, "score": score, "warning": warning}


## Compone varias capturas en una sola hoja (grilla de `columns` columnas con margen oscuro).
static func compose_sheet(images: Array[Image], columns: int = 2, pad: int = 8) -> Image:
	if images.is_empty():
		return null
	var cols := clampi(columns, 1, images.size())
	var rows := int(ceil(float(images.size()) / float(cols)))
	var cell_w := 0
	var cell_h := 0
	for img: Image in images:
		cell_w = maxi(cell_w, img.get_width())
		cell_h = maxi(cell_h, img.get_height())
	var total_w := cols * cell_w + (cols + 1) * pad
	var total_h := rows * cell_h + (rows + 1) * pad
	var sheet := Image.create(total_w, total_h, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.08, 0.09, 0.11, 1.0))
	for i in images.size():
		var src := images[i].duplicate() as Image
		if src.get_format() != Image.FORMAT_RGBA8:
			src.convert(Image.FORMAT_RGBA8)
		var col := i % cols
		var row := i / cols
		var dst := Vector2i(pad + col * (cell_w + pad), pad + row * (cell_h + pad))
		sheet.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), dst)
	return sheet
