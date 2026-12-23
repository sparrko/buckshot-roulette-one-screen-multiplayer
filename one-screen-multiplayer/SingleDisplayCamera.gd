extends Node
class_name SingleDisplayCamera

enum Mode { IDLE, FLY_TO_PLAYER, OVERVIEW, SEQUENCE_VIEW }

var _mode : int = Mode.IDLE
var _dir_cam : Camera3D = null
var _intermed : Node = null
var _scene_root : Node = null
var _current_active_socket : int = -1
var _target_prop : Node = null
var _seq_prop : Node = null
var _is_overview_locked := false
var _hidden_ceiling_nodes : Array = []

var _flight_t := 0.0
var _flight_dur := 2.45
var _skip_exit_phase := false
var _p_start := Vector3.ZERO
var _q_start := Quaternion.IDENTITY
var _fov_start := 60.0
var _p_end := Vector3.ZERO
var _q_end := Quaternion.IDENTITY
var _fov_end := 60.0
var _table_center := Vector3.ZERO
var _arc_r0 := 2.0
var _arc_r1 := 2.0
var _arc_a0 := 0.0
var _arc_a1 := 0.0
var _switched_visibility := false

var _ov_t := 0.0
var _ov_dur := 0.75
var _ov_start_pos := Vector3.ZERO
var _ov_start_q := Quaternion.IDENTITY
var _ov_start_fov := 60.0
var _ov_target_pos := Vector3.ZERO
var _ov_target_q := Quaternion.IDENTITY
var _ov_target_fov := 82.0

const DUR_SWITCH_PLAYER := 2.45
const DUR_ENTER_FROM_VIEW := 1.45
const DUR_OVERVIEW := 0.75
const DUR_SEQUENCE := 0.75

func attach_to_match(scene_root: Node, intermed: Node) -> void:
	_scene_root = scene_root
	_intermed = intermed
	_mode = Mode.IDLE
	_current_active_socket = -1
	_target_prop = null
	_seq_prop = null
	_is_overview_locked = false
	_hidden_ceiling_nodes.clear()
	if is_instance_valid(_dir_cam):
		_dir_cam.queue_free()
	_dir_cam = Camera3D.new()
	_dir_cam.name = "PhoneMPDirectorCamera"
	_dir_cam.fov = 60.0
	_dir_cam.near = 0.05
	_dir_cam.far = 200.0
	scene_root.add_child.call_deferred(_dir_cam)
	call_deferred("_deferred_init_cameras")

func _deferred_init_cameras() -> void:
	await get_tree().process_frame
	initialize_all_player_cameras()

func initialize_all_player_cameras() -> void:
	for p in _get_all_props():
		_apply_home_socket_direct(p)
	_hide_defibs_and_self_ui()

func _hide_defibs_and_self_ui() -> void:
	for p in _get_all_props():
		var sm = p.get("state_manager")
		var inside_obj = sm.get("array_inside_obj") if sm != null else null
		var inside_ui = sm.get("array_inside_ui") if sm != null else null

		var death_node = p.get("death")
		if death_node != null and death_node.get("defib") != null and is_instance_valid(death_node.defib):
			death_node.defib.visible = false
			if inside_obj is Array:
				inside_obj.erase(death_node.defib)

		var cam_node = p.get("cam")
		if cam_node != null and cam_node.get("defib") != null and is_instance_valid(cam_node.defib):
			cam_node.defib.visible = false
			if inside_obj is Array:
				inside_obj.erase(cam_node.defib)

		var sg_node = p.get("shotgun")
		if sg_node != null and sg_node.get("ui_you") != null and is_instance_valid(sg_node.ui_you):
			sg_node.ui_you.visible = false
			sg_node.ui_you.modulate.a = 0.0
			if inside_ui is Array:
				inside_ui.erase(sg_node.ui_you)

		var hp_node = p.get("hover_pan")
		if hp_node != null and hp_node.get("ui_self") != null and is_instance_valid(hp_node.ui_self):
			hp_node.ui_self.visible = false
			hp_node.ui_self.modulate.a = 0.0
			if inside_ui is Array:
				inside_ui.erase(hp_node.ui_self)

func _enforce_hidden_overlays() -> void:
	for p in _get_all_props():
		if p.death and is_instance_valid(p.death.defib) and p.death.defib.visible:
			p.death.defib.visible = false
		if p.cam and is_instance_valid(p.cam.defib) and p.cam.defib.visible:
			p.cam.defib.visible = false
		if p.shotgun and is_instance_valid(p.shotgun.ui_you) and p.shotgun.ui_you.visible:
			p.shotgun.ui_you.visible = false
		if p.hover_pan and is_instance_valid(p.hover_pan.ui_self) and p.hover_pan.ui_self.visible:
			p.hover_pan.ui_self.visible = false

func _update_nametag_fade() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for p in _get_all_props():
		if p.state_manager == null or p.state_manager.nametag == null or not is_instance_valid(p.state_manager.nametag):
			continue
		var tag : Label3D = p.state_manager.nametag
		var dist : float = cam.global_position.distance_to(tag.global_position)
		var alpha : float = clampf((dist - 1.05) / 1.55, 0.0, 1.0)
		tag.modulate.a = alpha
		tag.outline_modulate.a = alpha

func _apply_home_socket_direct(prop: Node) -> void:
	if not is_instance_valid(prop) or prop.cam == null:
		return
	var cm = prop.cam
	for sock in cm.socketArray:
		if sock.socketName == "home":
			cm.moving = false
			cm.lerp_previous = "home"
			cm.activeSocket = "home"
			cm.obj.transform.origin = sock.pos
			cm.obj.rotation_degrees = sock.rot
			cm.cam.fov = sock.fov
			if cm.defib:
				cm.defib.transform.origin = cm.GetDefibPosition(sock.fov)
			return

func _get_socket_world_transform(prop: Node, socket_name: String) -> Dictionary:
	if not is_instance_valid(prop) or prop.cam == null:
		return {}
	var cm = prop.cam
	for sock in cm.socketArray:
		if sock.socketName == socket_name:
			var old_pos : Vector3 = cm.obj.transform.origin
			var old_rot : Vector3 = cm.obj.rotation_degrees
			cm.obj.transform.origin = sock.pos
			cm.obj.rotation_degrees = sock.rot
			var xf : Transform3D = cm.cam.global_transform
			cm.obj.transform.origin = old_pos
			cm.obj.rotation_degrees = old_rot
			return {"xf": xf, "fov": sock.fov}
	return {}

func detach() -> void:
	_set_ceiling_hidden(false)
	_mode = Mode.IDLE
	_intermed = null
	_scene_root = null
	_target_prop = null
	_seq_prop = null
	_current_active_socket = -1
	_is_overview_locked = false
	if is_instance_valid(_dir_cam):
		_dir_cam.queue_free()
	_dir_cam = null

func is_overview() -> bool:
	return _is_overview_locked

func toggle_overview() -> void:
	if not is_instance_valid(_intermed):
		return
	if _is_overview_locked:
		_is_overview_locked = false
		_set_ceiling_hidden(false)
		if _current_active_socket >= 0:
			fly_to_socket(_current_active_socket, true)
	else:
		enter_overview(true)

func enter_overview(lock_user: bool = false) -> void:
	if not is_instance_valid(_intermed) or not is_instance_valid(_dir_cam):
		return
	_is_overview_locked = lock_user
	_compute_table_center()

	var active_cam := get_viewport().get_camera_3d()
	if active_cam:
		_ov_start_pos = active_cam.global_position
		_ov_start_q = active_cam.global_transform.basis.get_rotation_quaternion()
		_ov_start_fov = active_cam.fov
	else:
		_ov_start_pos = _table_center + Vector3(0.0, 2.5, 2.0)
		_ov_start_q = Quaternion.IDENTITY
		_ov_start_fov = 60.0

	for p in _get_all_props():
		if p.is_active:
			p.is_active = false
			p.state_manager.SetState()

	_set_ceiling_hidden(true)

	var ceiling_y := _table_center.y + 3.25
	var world3d := _dir_cam.get_world_3d()
	if world3d:
		var space := world3d.direct_space_state
		var q := PhysicsRayQueryParameters3D.create(
			_table_center + Vector3(0.0, 0.35, 0.0),
			_table_center + Vector3(0.0, 4.8, 0.0)
		)
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and hit.has("position"):
			var hy : float = hit["position"].y
			if hy > _table_center.y + 1.4:
				ceiling_y = minf(ceiling_y, hy - 0.18)

	_ov_target_pos = Vector3(_table_center.x, ceiling_y, _table_center.z + 0.14)
	_ov_target_q = _look_quat(_ov_target_pos, _table_center)
	_ov_target_fov = 84.0
	_ov_dur = DUR_OVERVIEW
	_ov_t = 0.0

	_dir_cam.global_transform = Transform3D(Basis(_ov_start_q), _ov_start_pos)
	_dir_cam.fov = _ov_start_fov
	_dir_cam.current = true
	_mode = Mode.OVERVIEW

func fly_to_shell_sequence() -> void:
	if not is_instance_valid(_intermed) or not is_instance_valid(_dir_cam):
		return
	if _is_overview_locked:
		return

	_set_ceiling_hidden(false)
	_compute_table_center()

	var ref_prop = _intermed.intermed_properties
	if ref_prop == null or not is_instance_valid(ref_prop):
		var all_p := _get_all_props()
		if not all_p.is_empty():
			ref_prop = all_p[0]
	if ref_prop == null:
		return

	var sock_name := "sequence socket_" + str(ref_prop.socket_number)
	var sock_info := _get_socket_world_transform(ref_prop, sock_name)
	if sock_info.is_empty():
		return

	var active_cam := get_viewport().get_camera_3d()
	if active_cam:
		_ov_start_pos = active_cam.global_position
		_ov_start_q = active_cam.global_transform.basis.get_rotation_quaternion()
		_ov_start_fov = active_cam.fov
	else:
		_ov_start_pos = _table_center + Vector3(0, 2.5, 2.0)
		_ov_start_q = Quaternion.IDENTITY
		_ov_start_fov = 60.0

	for p in _get_all_props():
		if p.is_active:
			p.is_active = false
			p.state_manager.SetState()

	_seq_prop = ref_prop
	_switched_visibility = false
	var target_xf : Transform3D = sock_info["xf"]
	_ov_target_pos = target_xf.origin
	_ov_target_q = target_xf.basis.get_rotation_quaternion()
	_ov_target_fov = float(sock_info["fov"])
	_ov_dur = DUR_SEQUENCE
	_ov_t = 0.0

	_dir_cam.global_transform = Transform3D(Basis(_ov_start_q), _ov_start_pos)
	_dir_cam.fov = _ov_start_fov
	_dir_cam.current = true
	_mode = Mode.SEQUENCE_VIEW

func fly_to_socket(target_socket: int, force_from_current: bool = false) -> void:
	if not is_instance_valid(_intermed) or not is_instance_valid(_dir_cam):
		return
	var target_prop := _get_prop(target_socket)
	if target_prop == null:
		return

	if _is_overview_locked and not force_from_current:
		_current_active_socket = target_socket
		return

	if _mode == Mode.IDLE and _current_active_socket == target_socket and target_prop.is_active and not force_from_current:
		_activate_player_fp(target_prop)
		return

	_set_ceiling_hidden(false)
	_compute_table_center()

	var from_cam := get_viewport().get_camera_3d()
	if from_cam:
		_p_start = from_cam.global_position
		_q_start = from_cam.global_transform.basis.get_rotation_quaternion()
		_fov_start = from_cam.fov
	else:
		_p_start = _table_center + Vector3(0, 2.8, 2.8)
		_q_start = Quaternion.IDENTITY
		_fov_start = 60.0

	var was_in_player := (_mode == Mode.IDLE and _current_active_socket >= 0 and _current_active_socket != target_socket)
	_skip_exit_phase = not was_in_player

	for p in _get_all_props():
		if p.is_active:
			p.is_active = false
			p.state_manager.SetState()

	_intermed.intermed_properties = target_prop
	_target_prop = target_prop
	_current_active_socket = target_socket
	_switched_visibility = false

	var home_info := _get_socket_world_transform(target_prop, "home")
	if not home_info.is_empty():
		var xf : Transform3D = home_info["xf"]
		_p_end = xf.origin
		_q_end = xf.basis.get_rotation_quaternion()
		_fov_end = float(home_info["fov"])
	else:
		_p_end = target_prop.cam.cam.global_position
		_q_end = target_prop.cam.cam.global_transform.basis.get_rotation_quaternion()
		_fov_end = target_prop.cam.cam.fov

	var v0 := Vector2(_p_start.x - _table_center.x, _p_start.z - _table_center.z)
	var v1 := Vector2(_p_end.x - _table_center.x, _p_end.z - _table_center.z)
	_arc_r0 = maxf(v0.length(), 0.35)
	_arc_r1 = maxf(v1.length(), 0.35)
	_arc_a0 = atan2(v0.y, v0.x) if v0.length() > 0.1 else atan2(v1.y, v1.x)
	_arc_a1 = atan2(v1.y, v1.x)
	var da := wrapf(_arc_a1 - _arc_a0, -PI, PI)
	_arc_a1 = _arc_a0 + da

	_dir_cam.global_transform = Transform3D(Basis(_q_start), _p_start)
	_dir_cam.fov = _fov_start
	_dir_cam.current = true

	_flight_dur = DUR_SWITCH_PLAYER if not _skip_exit_phase else DUR_ENTER_FROM_VIEW
	_flight_t = 0.0
	_mode = Mode.FLY_TO_PLAYER

func _process(delta: float) -> void:
	if is_instance_valid(_intermed):
		_enforce_hidden_overlays()
		_update_nametag_fade()
	if _mode == Mode.IDLE or not is_instance_valid(_dir_cam):
		return

	if _mode == Mode.OVERVIEW or _mode == Mode.SEQUENCE_VIEW:
		_ov_t += delta
		var u := _smootherstep(clampf(_ov_t / _ov_dur, 0.0, 1.0))
		var pos := _ov_start_pos.lerp(_ov_target_pos, u)
		var q := _ov_start_q.slerp(_ov_target_q, u)
		_dir_cam.global_transform = Transform3D(Basis(q), pos)
		_dir_cam.fov = lerpf(_ov_start_fov, _ov_target_fov, u)
		if _mode == Mode.SEQUENCE_VIEW and u >= 0.65 and not _switched_visibility and is_instance_valid(_seq_prop):
			_switched_visibility = true
			_seq_prop.is_active = true
			_seq_prop.state_manager.SetState()
		return

	if _mode == Mode.FLY_TO_PLAYER:
		if not is_instance_valid(_target_prop):
			_mode = Mode.IDLE
			return
		_flight_t += delta
		var raw := clampf(_flight_t / _flight_dur, 0.0, 1.0)
		var u := _smootherstep(raw)

		var pos := Vector3.ZERO
		var q := Quaternion.IDENTITY

		if _skip_exit_phase:
			var behind_dir := Vector3(_p_end.x - _table_center.x, 0.0, _p_end.z - _table_center.z)
			if behind_dir.length() < 0.1:
				behind_dir = Vector3(0, 0, 1)
			behind_dir = behind_dir.normalized()
			var p_mid := _p_end + behind_dir * 1.85 + Vector3(0.0, 0.75, 0.0)
			pos = _quad_bezier(_p_start, p_mid, _p_end, u)
			var q_mid := _look_quat(pos, _table_center)
			if u < 0.6:
				q = _q_start.slerp(q_mid, _smootherstep(u / 0.6))
			else:
				q = q_mid.slerp(_q_end, _smootherstep((u - 0.6) / 0.4))
		else:
			var ang_t := _smootherstep(clampf((u - 0.14) / 0.72, 0.0, 1.0))
			var ang := lerpf(_arc_a0, _arc_a1, ang_t)
			var base_r := lerpf(_arc_r0, _arc_r1, ang_t)
			var r_bump := 2.05 * pow(sin(u * PI), 0.68)
			var r := base_r + r_bump
			var y := lerpf(_p_start.y, _p_end.y, u) + 0.85 * sin(u * PI)
			pos = Vector3(_table_center.x + cos(ang) * r, y, _table_center.z + sin(ang) * r)

			var q_center := _look_quat(pos, _table_center)
			if u < 0.25:
				q = _q_start.slerp(q_center, _smootherstep(u / 0.25))
			elif u > 0.72:
				q = q_center.slerp(_q_end, _smootherstep((u - 0.72) / 0.28))
			else:
				q = q_center

		if raw >= 0.88 and not _switched_visibility:
			_switched_visibility = true
			_target_prop.is_active = true
			_target_prop.state_manager.SetState()

		_dir_cam.global_transform = Transform3D(Basis(q), pos)
		var mid_fov := 65.0
		if u < 0.5:
			_dir_cam.fov = lerpf(_fov_start, mid_fov, u * 2.0)
		else:
			_dir_cam.fov = lerpf(mid_fov, _fov_end, (u - 0.5) * 2.0)

		if raw >= 1.0:
			_activate_player_fp(_target_prop)
			_mode = Mode.IDLE

func _activate_player_fp(prop: Node) -> void:
	_hide_defibs_and_self_ui()
	for p in _get_all_props():
		var should_be_active : bool = (p == prop)
		if p.is_active != should_be_active:
			p.is_active = should_be_active
			p.state_manager.SetState()
	if is_instance_valid(_intermed):
		_intermed.intermed_properties = prop
		_intermed.intermed_description = prop.description
	if not prop.is_holding_shotgun and not prop.is_interacting_with_item and not prop.is_viewing_jammer:
		_apply_home_socket_direct(prop)
	_enforce_hidden_overlays()
	if prop.has_turn and not prop.is_holding_shotgun and not prop.is_viewing_jammer and prop.permissions:
		prop.permissions.SetItemPermissions(true, bool(prop.is_stealing_item))
	prop.cam.cam.current = true
	if prop.cursor:
		prop.cursor.SetCursor(false, false)

func _compute_table_center() -> void:
	var props := _get_all_props()
	if props.is_empty():
		_table_center = Vector3.ZERO
		return
	var sum := Vector3.ZERO
	var count := 0
	for p in props:
		var home_info := _get_socket_world_transform(p, "home")
		if not home_info.is_empty():
			var xf : Transform3D = home_info["xf"]
			sum += xf.origin
			count += 1
		elif p.cam and p.cam.cam:
			sum += p.cam.cam.global_position
			count += 1
	if count > 0:
		var avg := sum / float(count)
		_table_center = Vector3(avg.x, avg.y - 0.6, avg.z)

func _set_ceiling_hidden(hidden: bool) -> void:
	if not hidden:
		for entry in _hidden_ceiling_nodes:
			var n = entry["node"]
			if is_instance_valid(n):
				n.visible = entry["was_visible"]
		_hidden_ceiling_nodes.clear()
		return

	if not is_instance_valid(_scene_root):
		return
	_hidden_ceiling_nodes.clear()
	var stack : Array = [_scene_root]
	var ceiling_keywords := ["ceiling", "roof", "skybox", "theater light", "rotating rail", "rust base"]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is Node3D:
			var low : String = n.name.to_lower()
			var matched := false
			for kw in ceiling_keywords:
				if low.find(kw) != -1:
					matched = true
					break
			if matched:
				if n.visible:
					_hidden_ceiling_nodes.append({"node": n, "was_visible": true})
					n.visible = false
				continue
		for c in n.get_children():
			stack.append(c)

func _get_all_props() -> Array:
	if not is_instance_valid(_intermed) or not is_instance_valid(_intermed.instance_handler):
		return []
	return _intermed.instance_handler.instance_property_array

func _get_prop(socket_num: int) -> Node:
	for p in _get_all_props():
		if p.socket_number == socket_num:
			return p
	return null

static func _smootherstep(t: float) -> float:
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)

static func _quad_bezier(a: Vector3, b: Vector3, c: Vector3, t: float) -> Vector3:
	var it := 1.0 - t
	return a * (it * it) + b * (2.0 * it * t) + c * (t * t)

static func _look_quat(from_pos: Vector3, to_pos: Vector3) -> Quaternion:
	var dir := to_pos - from_pos
	if dir.length_squared() < 0.0001:
		return Quaternion.IDENTITY
	var basis := Basis.looking_at(dir.normalized(), Vector3.UP)
	return basis.get_rotation_quaternion()
