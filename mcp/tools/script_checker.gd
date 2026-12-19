extends SceneTree
## Subproceso de `validate_scripts`: carga cada script sin caché y deja marcas en stderr, en el
## mismo flujo que los errores del motor, para asociar cada error a su archivo.
## Uso: godot --headless --no-header --path <proyecto> --script <este> -- <res://a.gd> …
## No referencia nada del addon: corre fuera del editor.

func _initialize() -> void:
	for entry: String in OS.get_cmdline_user_args():
		if entry.begins_with("scene:"):
			var pair := entry.trim_prefix("scene:")
			var scene_path := pair.get_slice("|", 0)
			printerr("@@BEGIN " + entry)
			var packed := ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
			var instance: Node = packed.instantiate() if packed != null else null
			var ok := instance != null
			if instance != null:
				instance.free()
			printerr("@@END %s %s" % ["ok" if ok else "fail", entry])
			continue
		printerr("@@BEGIN " + entry)
		var script := ResourceLoader.load(entry, "", ResourceLoader.CACHE_MODE_IGNORE) as Script
		var ok := script != null
		printerr("@@END %s %s" % ["ok" if ok else "fail", entry])
	quit(0)
