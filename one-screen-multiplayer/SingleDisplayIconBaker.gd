extends Node

const ITEM_SCENES := {
	1: "res://multiplayer/instances/item instances/mp_item_handsaw.tscn",
	2: "res://multiplayer/instances/item instances/mp_item_magnifying glass.tscn",
	3: "res://multiplayer/instances/item instances/mp_item_jammer.tscn",
	4: "res://multiplayer/instances/item instances/mp_item_cigarettes.tscn",
	5: "res://multiplayer/instances/item instances/mp_item_beer.tscn",
	6: "res://multiplayer/instances/item instances/mp_item_burner phone.tscn",
	7: "res://multiplayer/instances/item instances/mp_item_expired medicine.tscn",
	8: "res://multiplayer/instances/item instances/mp_item_adrenaline.tscn",
	9: "res://multiplayer/instances/item instances/mp_item_inverter.tscn",
	10: "res://multiplayer/instances/item instances/mp_item_indicator remote.tscn",
}

func bake_missing_icons(icons_dir: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(icons_dir)

	var missing : Array = []
	for item_id in ITEM_SCENES.keys():
		var out_path : String = icons_dir + "/item_%d.png" % item_id
		if not FileAccess.file_exists(out_path):
			missing.append(item_id)
	if missing.is_empty():
		return

	var vp := SubViewport.new()
	vp.size = Vector2i(256, 256)
	vp.own_world_3d = true
	vp.transparent_bg = false
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.04, 0.04, 0.04, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.88, 0.90, 0.88, 1.0)
	env.ambient_light_energy = 1.2
	world_env.environment = env
	vp.add_child(world_env)

	var key_light := DirectionalLight3D.new()
	key_light.light_energy = 1.85
	key_light.light_color = Color(1.0, 0.97, 0.92)
	key_light.rotation_degrees = Vector3(-55, 35, 0)
	vp.add_child(key_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.light_energy = 0.8
	rim_light.light_color = Color(0.75, 0.92, 0.82)
	rim_light.rotation_degrees = Vector3(-25, -145, 0)
	vp.add_child(rim_light)

	var cam := Camera3D.new()
	cam.fov = 34.0
	cam.near = 0.01
	cam.far = 100.0
	cam.current = true
	vp.add_child(cam)

	var holder := Node3D.new()
	vp.add_child(holder)

	await get_tree().process_frame

	for item_id in missing:
		var scene_path : String = ITEM_SCENES[item_id]
		if not ResourceLoader.exists(scene_path):
			continue
		var packed = ResourceLoader.load(scene_path)
		if not (packed is PackedScene):
			continue

		var inst : Node3D = packed.instantiate()
		_strip_scripts(inst)
		holder.add_child(inst)
		inst.transform = Transform3D.IDENTITY

		await get_tree().process_frame

		var aabb := _compute_merged_aabb(inst)
		if aabb.size.length() < 0.001:
			aabb = AABB(Vector3(-0.2, -0.2, -0.2), Vector3(0.4, 0.4, 0.4))
		var center := aabb.position + aabb.size * 0.5
		var max_dim := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
		var dist := maxf(max_dim * 1.9, 0.25)

		if int(item_id) == 5:
			var cam_pos := center + Vector3(0.18, 0.30, 1.0).normalized() * dist
			cam.look_at_from_position(cam_pos, center, Vector3.UP)
		else:
			var cam_pos := center + Vector3(0.0, 0.96, 0.28).normalized() * dist
			cam.look_at_from_position(cam_pos, center, Vector3(0, 0, -1))

		await get_tree().process_frame
		await get_tree().process_frame

		var img := vp.get_texture().get_image()
		if img:
			var out_path : String = icons_dir + "/item_%d.png" % item_id
			img.save_png(out_path)

		inst.queue_free()
		await get_tree().process_frame

	vp.queue_free()
	print("[PhoneMP] Baked %d 3D item icons into %s" % [missing.size(), icons_dir])

func _strip_scripts(node: Node) -> void:
	if node.get_script() != null:
		node.set_script(null)
	for child in node.get_children():
		_strip_scripts(child)

func _compute_merged_aabb(root: Node) -> AABB:
	var has_any := false
	var merged := AABB()
	var stack : Array = [root]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and n.visible and n.mesh != null:
			var local_aabb : AABB = n.get_aabb()
			var xf : Transform3D = n.global_transform
			var corners := [
				Vector3(local_aabb.position.x, local_aabb.position.y, local_aabb.position.z),
				Vector3(local_aabb.end.x, local_aabb.position.y, local_aabb.position.z),
				Vector3(local_aabb.position.x, local_aabb.end.y, local_aabb.position.z),
				Vector3(local_aabb.position.x, local_aabb.position.y, local_aabb.end.z),
				Vector3(local_aabb.end.x, local_aabb.end.y, local_aabb.position.z),
				Vector3(local_aabb.end.x, local_aabb.position.y, local_aabb.end.z),
				Vector3(local_aabb.position.x, local_aabb.end.y, local_aabb.end.z),
				Vector3(local_aabb.end.x, local_aabb.end.y, local_aabb.end.z),
			]
			for c in corners:
				var wc : Vector3 = xf * c
				if not has_any:
					merged = AABB(wc, Vector3.ZERO)
					has_any = true
				else:
					merged = merged.expand(wc)
		for ch in n.get_children():
			stack.append(ch)
	return merged
