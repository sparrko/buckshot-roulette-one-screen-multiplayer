extends Node

var _mod_dir := ""
var _pck_loaded := false
var _log_file : FileAccess = null

var server : Node = null
var lobby_ui : CanvasLayer = null
var camera_director : Node = null
var icon_baker : Node = null

var _qr_script = null
var _server_script = null
var _lobby_ui_script = null
var _camera_script = null
var _icon_baker_script = null
var _i18n_script = null
var _last_locale := ""
var _menu_phone_lbl : Label = null
var _menu_phone_bc : Node = null

var phone_mode_enabled : bool = false
var session_id : String = ""
var _orig_steam_online : bool = false
var _orig_steam_id : int = 0
var _orig_steam_name : String = ""

var players : Array[Dictionary] = []
var _next_user_id := 9001

var in_match := false
var _match_attached := false
var _in_outro : bool = false
var _starting_from_lobby := false
var match_rounds := 3
var match_skip_intro := false
var _intermed : Node = null
var _sync_accum := 0.0

var phone_hover_parent : Node3D = null

var _native_lobby_ui : Node = null
var _native_lobby_mgr : Node = null
var _native_lobby_ctrl : Node = null
var _slot0_kick_ctrl : Control = null
var _native_qr_panel : Control = null
var _native_qr_rect : TextureRect = null
var _native_qr_url_label : Label = null
var _native_qr_ip_btn : Button = null
var _native_qr_ref_btn : Button = null

var _censor_plane_3d : MeshInstance3D = null
var _censor_mat_3d : StandardMaterial3D = null
var _censor_tween : Tween = null
var _censor_images : Array[String] = []
var _last_censor_idx : int = -1
var _censor_token := 0

var _last_patched_scene_id : int = 0
var _last_kick_msec : int = 0
var _hover_cam_tween : Tween = null

func _log(msg: String) -> void:
	print("[PhoneMP] ", msg)
	if _log_file == null and _mod_dir != "":
		_log_file = FileAccess.open(_mod_dir + "/last_run.log", FileAccess.WRITE)
	if _log_file != null:
		_log_file.store_line(msg)
		_log_file.flush()

func _ready() -> void:
	randomize()
	session_id = "%d_%d" % [int(Time.get_unix_time_from_system()), randi()]

	_orig_steam_online = bool(GlobalSteam.ONLINE)
	_orig_steam_id = int(GlobalSteam.STEAM_ID)
	_orig_steam_name = str(GlobalSteam.STEAM_NAME)

	_mod_dir = get_script().resource_path.get_base_dir()
	if _mod_dir == "" or _mod_dir.begins_with("res://") or _mod_dir.begins_with("."):
		_mod_dir = OS.get_executable_path().get_base_dir() + "/one-screen-multiplayer"
	_log("Mod dir: %s | session_id=%s" % [_mod_dir, session_id])

	var pck_path := _mod_dir + "/one-screen-multiplayer.pck"
	if FileAccess.file_exists(pck_path):
		_pck_loaded = ProjectSettings.load_resource_pack(pck_path, true)
		_log("Loaded one-screen-multiplayer.pck: " + str(_pck_loaded))
		call_deferred("_reload_patched_scripts_deferred")
	else:
		_log("WARNING: one-screen-multiplayer.pck not found at: " + pck_path)

	_qr_script = load(_mod_dir + "/SingleDisplayQR.gd")
	_server_script = load(_mod_dir + "/SingleDisplayServer.gd")
	_lobby_ui_script = load(_mod_dir + "/SingleDisplayLobbyUI.gd")
	_camera_script = load(_mod_dir + "/SingleDisplayCamera.gd")
	_icon_baker_script = load(_mod_dir + "/SingleDisplayIconBaker.gd")
	_i18n_script = load(_mod_dir + "/SingleDisplayI18n.gd")
	_last_locale = TranslationServer.get_locale()
	_scan_censor_images()

	server = _server_script.new()
	add_child(server)
	server.client_connected.connect(_on_client_connected)
	server.client_disconnected.connect(_on_client_disconnected)
	server.message_received.connect(_on_ws_message)
	server.start_servers(_mod_dir + "/web/index.html")

	camera_director = _camera_script.new()
	add_child(camera_director)

	icon_baker = _icon_baker_script.new()
	add_child(icon_baker)
	call_deferred("_bake_icons_deferred")

	lobby_ui = _lobby_ui_script.new()
	lobby_ui.set("qr_script", _qr_script)
	lobby_ui.set("server_script", _server_script)
	lobby_ui.set("i18n_script", _i18n_script)
	add_child(lobby_ui)
	lobby_ui.toggle_camera_requested.connect(_on_toggle_camera_requested)
	lobby_ui.skip_turn_requested.connect(_on_skip_turn_requested)
	lobby_ui.restart_match_requested.connect(_on_restart_match_requested)
	lobby_ui.return_to_lobby_requested.connect(_on_return_to_lobby_requested)
	lobby_ui.ip_changed.connect(_on_ip_changed)

	call_deferred("_patch_live_menu")
	if OS.get_environment("SDM_TEST_LOBBY") == "1":
		phone_mode_enabled = true
		GlobalSteam.ONLINE = true
		get_tree().call_deferred("change_scene_to_file", "res://multiplayer/scenes/mp_lobby.tscn")
	elif OS.get_environment("SDM_TEST_ORIG_LOBBY") == "1":
		phone_mode_enabled = false
		get_tree().call_deferred("change_scene_to_file", "res://multiplayer/scenes/mp_lobby.tscn")
	_log("Ready! F8 = menu/QR, Tab = overview camera in match.")

func _reload_patched_scripts_deferred() -> void:
	if not _pck_loaded:
		return
	var patched_scripts := [
		"res://multiplayer/scripts/MP_LobbyController.gd",
		"res://multiplayer/scripts/MP_LobbyManager.gd",
		"res://multiplayer/scripts/global scripts/MP_LobbyUI.gd",
		"res://multiplayer/scripts/global scripts/MP_UserInstanceHandler.gd",
		"res://multiplayer/scripts/global scripts/MP_RoundManager.gd",
		"res://multiplayer/scripts/global scripts/MP_PacketVerification.gd",
		"res://multiplayer/scripts/global scripts/MP_OutroManager.gd",
		"res://multiplayer/scripts/user scripts/MP_ItemInteraction.gd",
		"res://multiplayer/scripts/user scripts/MP_BurnerPhone.gd",
		"res://multiplayer/scripts/user scripts/MP_InteractionManager.gd",
		"res://multiplayer/scripts/user scripts/MP_ShotgunInteraction.gd",
	]
	for sp in patched_scripts:
		var sc = ResourceLoader.load(sp, "", ResourceLoader.CACHE_MODE_REPLACE)
		if sc is GDScript:
			sc.source_code = FileAccess.get_file_as_string(sp)
			var rerr = sc.reload(true)
			_log("Reloaded " + sp.get_file() + " err=" + str(rerr))

func _bake_icons_deferred() -> void:
	if icon_baker:
		icon_baker.bake_missing_icons(_mod_dir + "/web/icons")

func restore_original_steam_state() -> void:
	GlobalSteam.ONLINE = _orig_steam_online
	GlobalSteam.STEAM_ID = _orig_steam_id
	GlobalSteam.STEAM_NAME = _orig_steam_name

func on_exit_phone_lobby() -> void:
	phone_mode_enabled = false
	in_match = false
	_in_outro = false
	_starting_from_lobby = false
	GlobalVariables.mp_debugging = false
	GlobalSteam.LOBBY_ID = 0
	GlobalSteam.HOST_ID = 0
	GlobalSteam.LOBBY_MEMBERS.clear()
	restore_original_steam_state()
	_native_lobby_ui = null
	_native_lobby_mgr = null
	_slot0_kick_ctrl = null

func _scan_censor_images() -> void:
	_censor_images.clear()
	var dir_path := _mod_dir + "/censor_images"
	var dir := DirAccess.open(dir_path)
	if dir == null:
		_log("Censor images dir not found: " + dir_path)
		return
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if not dir.current_is_dir():
			var ext := fn.get_extension().to_lower()
			if ext in ["png", "jpg", "jpeg", "webp"]:
				_censor_images.append(dir_path + "/" + fn)
		fn = dir.get_next()
	dir.list_dir_end()
	_censor_images.sort()
	_log("Loaded %d censor images" % _censor_images.size())

func _hide_censor_plane_3d() -> void:
	if is_instance_valid(_censor_tween):
		_censor_tween.kill()
	_censor_tween = null
	if is_instance_valid(_censor_plane_3d):
		_censor_plane_3d.visible = false
	if _censor_mat_3d != null:
		_censor_mat_3d.albedo_color.a = 0.0

func _load_censor_texture_4x3(img_path: String) -> Texture2D:
	var img : Image = Image.load_from_file(img_path)
	if img == null or img.is_empty():
		return null
	var w : int = img.get_width()
	var h : int = img.get_height()
	if w * 3 > h * 4:
		var cw : int = maxi(4, int((h * 4) / 3))
		var ox : int = int((w - cw) / 2)
		img = img.get_region(Rect2i(ox, 0, cw, h))
	elif h * 4 > w * 3:
		var ch : int = maxi(3, int((w * 3) / 4))
		var oy : int = int((h - ch) / 2)
		img = img.get_region(Rect2i(0, oy, w, ch))
	return ImageTexture.create_from_image(img)

func show_magnifier_censor(anim_duration: float, shell_branch: Node = null) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var sb : Node = shell_branch
	if sb == null or not is_instance_valid(sb):
		var cur_prop = _get_prop(_get_current_turn_socket())
		if cur_prop != null and is_instance_valid(cur_prop) and cur_prop.get("item_interaction") != null:
			sb = cur_prop.item_interaction.get("shell_branch_inspection")
	var sg_parent : Node3D = null
	if sb != null and is_instance_valid(sb):
		var single_shell : Node = sb.get_parent()
		var win_parent : Node = single_shell.get_parent() if single_shell != null else null
		var cand : Node = win_parent.get_parent() if win_parent != null else null
		if cand is Node3D:
			sg_parent = cand
	if sg_parent == null:
		return

	_hide_censor_plane_3d()

	var plane : MeshInstance3D = null
	var mat : StandardMaterial3D = null
	var existing : Node = sg_parent.get_node_or_null("PhoneMP_CensorPlane")
	if existing is MeshInstance3D:
		plane = existing
		if plane.material_override is StandardMaterial3D:
			mat = plane.material_override
	if plane == null:
		plane = MeshInstance3D.new()
		plane.name = "PhoneMP_CensorPlane"
		var quad := QuadMesh.new()
		quad.size = Vector2(1.60, 1.20)
		plane.mesh = quad
		plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plane.position = Vector3(0.35, 0.0, 0.28)
		var r : float = deg_to_rad(18.0)
		plane.basis = Basis(Vector3(0.0, -cos(r), -sin(r)), Vector3(0.0, sin(r), -cos(r)), Vector3(1.0, 0.0, 0.0)).orthonormalized()
		mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mat.render_priority = 5
		mat.albedo_color = Color(0.88, 0.88, 0.88, 0.0)
		plane.material_override = mat
		plane.visible = false
		sg_parent.add_child(plane)
	elif mat == null:
		mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mat.render_priority = 5
		mat.albedo_color = Color(0.88, 0.88, 0.88, 0.0)
		plane.material_override = mat

	var tex : Texture2D = null
	if not _censor_images.is_empty():
		var idx : int = randi() % _censor_images.size()
		if _censor_images.size() > 1 and idx == _last_censor_idx:
			idx = (idx + 1 + randi() % (_censor_images.size() - 1)) % _censor_images.size()
		_last_censor_idx = idx
		tex = _load_censor_texture_4x3(_censor_images[idx])
	if tex == null:
		var fallback := Image.create(4, 3, false, Image.FORMAT_RGBA8)
		fallback.fill(Color(0.05, 0.05, 0.05, 1.0))
		tex = ImageTexture.create_from_image(fallback)
	mat.albedo_texture = tex
	mat.albedo_color.a = 0.0
	plane.visible = false

	_censor_plane_3d = plane
	_censor_mat_3d = mat
	_censor_token += 1
	var my_token : int = _censor_token
	_run_censor_sequence(my_token, anim_duration, plane, mat)

func _run_censor_sequence(token: int, anim_duration: float, plane: MeshInstance3D, mat: StandardMaterial3D) -> void:
	await get_tree().create_timer(1.42, false).timeout
	if token != _censor_token or not is_instance_valid(plane) or mat == null:
		return
	mat.albedo_color.a = 0.0
	plane.visible = true
	if is_instance_valid(_censor_tween):
		_censor_tween.kill()
	_censor_tween = create_tween()
	_censor_tween.set_trans(Tween.TRANS_QUAD)
	_censor_tween.set_ease(Tween.EASE_OUT)
	_censor_tween.tween_property(mat, "albedo_color:a", 1.0, 0.18)

	var hold : float = clampf(anim_duration - 2.77, 0.75, 1.15)
	await get_tree().create_timer(0.18 + hold, false).timeout
	if token != _censor_token or not is_instance_valid(plane) or mat == null:
		return
	if is_instance_valid(_censor_tween):
		_censor_tween.kill()
	_censor_tween = create_tween()
	_censor_tween.set_trans(Tween.TRANS_QUAD)
	_censor_tween.set_ease(Tween.EASE_IN)
	_censor_tween.tween_property(mat, "albedo_color:a", 0.0, 0.20)

	await get_tree().create_timer(0.21, false).timeout
	if token != _censor_token or not is_instance_valid(plane):
		return
	plane.visible = false

func _ancestors_of(n: Node) -> Array:
	var out : Array = []
	var cur : Node = n
	while cur != null:
		out.append(cur)
		cur = cur.get_parent()
	return out

func _find_lca_and_rows(a: Node, b: Node) -> Dictionary:
	var anc_a : Array = _ancestors_of(a)
	var cur : Node = b
	var prev_b : Node = null
	while cur != null:
		var idx := anc_a.find(cur)
		if idx != -1:
			var row_a : Node = anc_a[idx - 1] if idx > 0 else a
			return {"parent": cur, "row_a": row_a, "row_b": prev_b if prev_b != null else b}
		prev_b = cur
		cur = cur.get_parent()
	return {}

func _direct_child_under(ancestor: Node, target: Node) -> Node:
	var cur : Node = target
	while cur != null and cur.get_parent() != ancestor:
		cur = cur.get_parent()
	return cur

func _patch_live_menu() -> void:
	var cs := get_tree().current_scene
	if cs == null:
		return
	var sid := cs.get_instance_id()
	if sid == _last_patched_scene_id:
		return

	var stack : Array = [cs]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n.get_script() != null and n.get("buttons") != null and n.get("buttons_options") != null:
			_last_patched_scene_id = sid
			if not in_match and not _starting_from_lobby and OS.get_environment("SDM_AUTOSTART") != "1" and OS.get_environment("SDM_TEST_LOBBY") != "1":
				phone_mode_enabled = false
				restore_original_steam_state()

			var btns = n.get("buttons")
			if not (btns is Array) or btns.size() <= 22:
				return
			var start_bc = btns[0]
			var opt_bc = btns[1]
			var mp_bc = btns[22]
			if start_bc == null or opt_bc == null or mp_bc == null:
				return

			var info := _find_lca_and_rows(start_bc, mp_bc)
			if info.is_empty():
				_log("WARNING: Could not find common parent for menu buttons")
				return

			var list_parent : Node = info["parent"]
			var start_row : Node = info["row_a"]
			var mp_row : Node = info["row_b"]
			var opt_row : Node = _direct_child_under(list_parent, opt_bc)
			if opt_row == null:
				_log("WARNING: Could not find opt_row under " + list_parent.name)
				return

			if list_parent.get_node_or_null("true button_phone_multiplayer") != null or list_parent.get_node_or_null("button_phone_multiplayer") != null:
				return

			var mp_btn_ctrl : Node = mp_bc.get_parent()
			var opt_btn_ctrl : Node = opt_bc.get_parent()
			var mp_ui = mp_bc.get("ui")
			var mp_t = mp_bc.get("t")
			var opt_ui = opt_bc.get("ui")

			var btn_text := tr_mod("menu_btn")
			var phone_bc : Node = null
			var phone_true_btn : Node = null
			var phone_lbl : Label = null

			if mp_ui is Label and not mp_btn_ctrl.is_ancestor_of(mp_ui):
				var mp_lbl_ctrl : Label = mp_ui
				var step_y : float = 25.0
				if opt_ui is Control:
					var dy : float = opt_ui.position.y - mp_lbl_ctrl.position.y
					if dy >= 10.0:
						step_y = dy

				var seen_shift := {}
				for b_idx in [1, 2, 3]:
					if b_idx < btns.size() and btns[b_idx] != null:
						var bci = btns[b_idx]
						for cand_node in [bci.get_parent(), bci.get("ui"), bci.get("t")]:
							if cand_node is Control and not seen_shift.has(cand_node):
								seen_shift[cand_node] = true
								cand_node.position.y += step_y

				var dup_lbl_node : Node = mp_lbl_ctrl.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS)
				if dup_lbl_node is Label:
					phone_lbl = dup_lbl_node
					phone_lbl.name = "button_phone_multiplayer"
					phone_lbl.text = btn_text
					phone_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
					phone_lbl.clip_text = false
					phone_lbl.position = Vector2(mp_lbl_ctrl.position.x, mp_lbl_ctrl.position.y + step_y)
					mp_lbl_ctrl.get_parent().add_child(phone_lbl)

				var dup_btn_node : Node = mp_btn_ctrl.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS)
				dup_btn_node.name = "true button_phone_multiplayer"
				var rel_bc_path : NodePath = mp_btn_ctrl.get_path_to(mp_bc)
				phone_bc = dup_btn_node.get_node_or_null(rel_bc_path)
				if phone_bc == null:
					_log("WARNING: Could not find phone_bc in duplicated true button")
					dup_btn_node.free()
					if is_instance_valid(phone_lbl):
						phone_lbl.queue_free()
					return

				phone_true_btn = dup_btn_node
				if phone_true_btn is Control and mp_btn_ctrl is Control:
					phone_true_btn.position = Vector2(mp_btn_ctrl.position.x, mp_btn_ctrl.position.y + step_y)
					var sx : float = maxf(0.1, absf(phone_true_btn.scale.x))
					var desired_screen_w := 380.0
					if phone_true_btn.size.x * sx < desired_screen_w:
						phone_true_btn.size.x = desired_screen_w / sx
						phone_true_btn.position.x = 480.0 - desired_screen_w * 0.5

				for prop_name in ["cursor", "speaker_press", "speaker_hover", "isActive", "isDynamic", "playing", "altsound", "adding_cursor", "ui_opacity_inactive", "ui_opacity_active", "pipe"]:
					phone_bc.set(prop_name, mp_bc.get(prop_name))
				phone_bc.set("orig", btn_text)
				if phone_lbl != null:
					phone_bc.set("ui", phone_lbl)
					if mp_t != null:
						phone_bc.set("t", phone_lbl)

				var target_menu_mgr : Node = n
				phone_bc.connect("is_pressed", func(): _on_phone_multiplayer_pressed(target_menu_mgr))
				mp_btn_ctrl.get_parent().add_child(phone_true_btn)
			else:
				var phone_row : Node = mp_row.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS)
				phone_row.name = "button_phone_multiplayer"
				var rel_bc_path2 : NodePath = mp_row.get_path_to(mp_bc)
				phone_bc = phone_row.get_node_or_null(rel_bc_path2)
				if phone_bc == null:
					phone_row.free()
					return
				var rel_btn_path2 : NodePath = mp_row.get_path_to(mp_btn_ctrl)
				phone_true_btn = phone_row.get_node_or_null(rel_btn_path2)
				if mp_t is Label and mp_row.is_ancestor_of(mp_t):
					var cand = phone_row.get_node_or_null(mp_row.get_path_to(mp_t))
					if cand is Label:
						phone_lbl = cand
						phone_lbl.text = btn_text
						phone_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
						phone_lbl.clip_text = false
				for prop_name in ["cursor", "speaker_press", "speaker_hover", "isActive", "isDynamic", "playing", "altsound", "adding_cursor", "ui_opacity_inactive", "ui_opacity_active", "pipe"]:
					phone_bc.set(prop_name, mp_bc.get(prop_name))
				phone_bc.set("orig", btn_text)
				if phone_lbl != null:
					phone_bc.set("t", phone_lbl)
					phone_bc.set("ui", phone_lbl)
				var target_menu_mgr2 : Node = n
				phone_bc.connect("is_pressed", func(): _on_phone_multiplayer_pressed(target_menu_mgr2))
				list_parent.add_child(phone_row)
				if list_parent is BoxContainer:
					list_parent.move_child(phone_row, mp_row.get_index() + 1)

			if mp_btn_ctrl is Control and phone_true_btn is Control:
				if mp_btn_ctrl.focus_neighbor_bottom != NodePath(""):
					mp_btn_ctrl.focus_neighbor_bottom = mp_btn_ctrl.get_path_to(phone_true_btn)
				phone_true_btn.focus_neighbor_top = phone_true_btn.get_path_to(mp_btn_ctrl)
				if opt_btn_ctrl is Control:
					phone_true_btn.focus_neighbor_bottom = phone_true_btn.get_path_to(opt_btn_ctrl)
					if opt_btn_ctrl.focus_neighbor_top != NodePath(""):
						opt_btn_ctrl.focus_neighbor_top = opt_btn_ctrl.get_path_to(phone_true_btn)

			btns.append(phone_bc)
			_menu_phone_lbl = phone_lbl
			_menu_phone_bc = phone_bc

			var ver_lbl = n.get("version")
			if ver_lbl is Label and ver_lbl.get_parent() != null and ver_lbl.get_parent().get_node_or_null("label_mod_version") == null:
				var mod_ver_node : Node = ver_lbl.duplicate(0)
				if mod_ver_node is Label:
					var mod_ver : Label = mod_ver_node
					mod_ver.name = "label_mod_version"
					mod_ver.text = "one-screen-multiplayer 1.0.1 by sparrko"
					mod_ver.autowrap_mode = TextServer.AUTOWRAP_OFF
					var base_fs : int = ver_lbl.get_theme_font_size("font_size")
					if base_fs <= 0:
						base_fs = 26
					var mod_fs : int = maxi(10, int(round(float(base_fs) * 0.78)))
					mod_ver.add_theme_font_size_override("font_size", mod_fs)
					var line_dy : float = maxf(13.0, float(mod_fs) * absf(ver_lbl.scale.y) * 1.55)
					mod_ver.position = Vector2(ver_lbl.position.x, ver_lbl.position.y - line_dy)
					ver_lbl.get_parent().add_child(mod_ver)
					_log("Mod version label added: '%s' @ %s (font_size=%d)" % [mod_ver.text, str(mod_ver.position), mod_fs])

			var mp_lbl_y : float = mp_ui.position.y if mp_ui is Control else -1.0
			var ph_lbl_y : float = phone_lbl.position.y if phone_lbl is Control else -1.0
			var opt_lbl_y : float = opt_ui.position.y if opt_ui is Control else -1.0
			_log("Menu patched: mp_lbl='%s'@(0,%s) phone_lbl@(0,%s) opt_lbl@(0,%s) phone_btn=%s" % [mp_ui.text if mp_ui is Label else "", str(mp_lbl_y), str(ph_lbl_y), str(opt_lbl_y), str(phone_true_btn.position if phone_true_btn is Control else Vector2.ZERO)])
			return
		for c in n.get_children():
			stack.append(c)

func current_lang() -> String:
	if _i18n_script:
		return _i18n_script.get_lang()
	return "en"

func tr_mod(key: String) -> String:
	if _i18n_script:
		return _i18n_script.t(key)
	return key

func _on_locale_changed() -> void:
	var btn_text := tr_mod("menu_btn")
	if is_instance_valid(_menu_phone_lbl):
		_menu_phone_lbl.text = btn_text
	if is_instance_valid(_menu_phone_bc):
		_menu_phone_bc.set("orig", btn_text)
	if lobby_ui:
		lobby_ui.apply_locale()
	if is_instance_valid(_native_qr_ref_btn):
		_native_qr_ref_btn.text = tr_mod("native_refresh")
	_refresh_native_qr()
	sync_lobby_members()
	if in_match:
		_update_hud()
	if server:
		server.broadcast_json({"type": "lang", "lang": current_lang()})
	_broadcast_state()

func _on_phone_multiplayer_pressed(menu_mgr: Node) -> void:
	_log("Clicked single display multiplayer -> opening phone lobby")
	phone_mode_enabled = true
	GlobalSteam.ONLINE = true
	GlobalVariables.message_to_forward = ""
	GlobalVariables.returning_to_main_menu_on_popup_close = false
	GlobalVariables.running_short_intro_in_lobby_scene = false
	if is_instance_valid(menu_mgr) and menu_mgr.has_method("StartMultiplayer"):
		menu_mgr.StartMultiplayer()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F8:
			if lobby_ui:
				lobby_ui.toggle_overlay()
				if lobby_ui.is_overlay_visible():
					lobby_ui.refresh_players(players, _get_current_turn_socket())
		elif event.keycode == KEY_TAB and in_match:
			if camera_director:
				camera_director.toggle_overview()
				if lobby_ui:
					lobby_ui.set_camera_overview(camera_director.is_overview())
				_update_hud()

func _process(delta: float) -> void:
	var cur_loc := TranslationServer.get_locale()
	if cur_loc != _last_locale:
		_last_locale = cur_loc
		_on_locale_changed()

	if not in_match:
		_patch_live_menu()

	if in_match:
		_sync_accum += delta
		if _sync_accum >= 0.25:
			_sync_accum = 0.0
			if _match_attached and not is_instance_valid(_intermed):
				_on_match_ended()
			elif _match_attached:
				_update_hud()
				_broadcast_state()

func _relative_pos_y(node: Control, ancestor: Control) -> float:
	var y := 0.0
	var cur : Node = node
	while cur != null and cur != ancestor:
		if cur is Control:
			y += cur.position.y
		cur = cur.get_parent()
	return y

func attach_to_lobby(lobby_ui_node: Node, lobby_mgr: Node, lobby_ctrl: Node) -> void:
	if not phone_mode_enabled:
		return
	_log("Attached to mp_lobby.tscn!")
	_native_lobby_ui = lobby_ui_node
	_native_lobby_mgr = lobby_mgr
	_native_lobby_ctrl = lobby_ctrl
	_starting_from_lobby = false
	in_match = false
	_match_attached = false
	_in_outro = false
	_intermed = null
	phone_hover_parent = null
	_slot0_kick_ctrl = null
	_censor_token += 1
	if is_instance_valid(_hover_cam_tween):
		_hover_cam_tween.kill()
		_hover_cam_tween = null
	_hide_censor_plane_3d()
	if camera_director:
		camera_director.detach()

	for i in range(players.size() - 1, -1, -1):
		if int(players[i]["peer_id"]) <= 0:
			players.remove_at(i)
		else:
			players[i]["ready"] = false
			players[i]["socket"] = -1
			players[i]["held_item_id"] = 0

	if lobby_ui:
		lobby_ui.set_in_match(false)
		lobby_ui.set_camera_overview(false)
		lobby_ui.refresh_players(players, -1)

	GlobalVariables.mp_debugging = true
	GlobalVariables.timeouts_enabled = false
	GlobalSteam.ONLINE = true
	GlobalSteam.LOBBY_ID = 1
	GlobalSteam.HOST_ID = 9001
	GlobalSteam.STEAM_ID = 9001
	GlobalVariables.steam_id_version_checked_array = []

	_hide_steam_and_discord_ui(lobby_ui_node)
	_setup_and_wire_native_kick_buttons(lobby_ui_node)
	_build_native_qr_panel(lobby_ui_node)
	sync_lobby_members()
	_broadcast_state()
	call_deferred("_broadcast_state")

func _ensure_kick_button_mgr(ctrl: Node) -> void:
	if not (ctrl is Node) or ctrl.get_child_count() == 0:
		return
	var btn := ctrl.get_child(0)
	if btn is Button and btn.get_child_count() > 0:
		var bc := btn.get_child(0)
		if bc.get("lobby_manager") == null and is_instance_valid(_native_lobby_mgr):
			bc.set("lobby_manager", _native_lobby_mgr)

func _wire_kick_button_press(ctrl: Node) -> void:
	if not (ctrl is Node) or ctrl.get_child_count() == 0:
		return
	var btn := ctrl.get_child(0)
	if btn is Button and not btn.has_meta("phonemp_kick_wired"):
		btn.set_meta("phonemp_kick_wired", true)
		btn.pressed.connect(func():
			if btn.get_child_count() > 0:
				var bc := btn.get_child(0)
				var sa = bc.get("sub_alias")
				if sa != null and str(sa) != "":
					kick_by_user_id(int(sa))
		)

func _setup_and_wire_native_kick_buttons(lui: Node) -> void:
	var kick_arr = lui.get("array_kick")
	if not (kick_arr is Array) or kick_arr.is_empty():
		return

	var pos_log := []
	for idx in range(kick_arr.size()):
		var k = kick_arr[idx]
		if k is Control:
			_ensure_kick_button_mgr(k)
			pos_log.append("%d:%s@%s" % [idx, k.name, str(k.position)])
	_log("Lobby array_kick: " + ", ".join(pos_log))

	var slot0_ok := false
	if kick_arr[0] is Control:
		var k0_cand : Control = kick_arr[0]
		if k0_cand.get_child_count() > 0 and k0_cand.get_child(0) is Button and k0_cand.get_child(0).get_child_count() > 0:
			var bc0 := k0_cand.get_child(0).get_child(0)
			if str(bc0.get("alias")) == "kick player in lobby":
				if kick_arr.size() < 2 or not (kick_arr[1] is Control) or k0_cand.position.y < kick_arr[1].position.y - 5.0:
					slot0_ok = true

	if slot0_ok:
		_slot0_kick_ctrl = kick_arr[0]
		_log("Slot 0 kick button using existing array_kick[0]")
	elif kick_arr.size() >= 2 and kick_arr[1] is Control:
		var k1 : Control = kick_arr[1]
		var parent := k1.get_parent()
		if parent != null:
			var existing := parent.get_node_or_null("PhoneMP_Kick0")
			if is_instance_valid(existing):
				existing.queue_free()
			var k0 : Control = k1.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS)
			k0.name = "PhoneMP_Kick0"
			var row_dy : float = (kick_arr[2].position.y - k1.position.y) if (kick_arr.size() >= 3 and kick_arr[2] is Control) else 36.0
			if row_dy <= 5.0:
				row_dy = 36.0
			k0.position = Vector2(k1.position.x, k1.position.y - row_dy)
			k0.size = k1.size
			k0.visible = false

			if k1.get_child_count() > 0 and k1.get_child(0) is Button and k1.get_child(0).get_child_count() > 0:
				var bc1 := k1.get_child(0).get_child(0)
				if k0.get_child_count() > 0 and k0.get_child(0) is Button and k0.get_child(0).get_child_count() > 0:
					var bc0 := k0.get_child(0).get_child(0)
					for pname in ["alias", "is_lobby_scene", "lobby_manager", "cursor", "speaker_button_press", "speaker_button_hover", "dont_set_cursor_to_point_after_press", "playing_sound_elsewhere", "ui_element_to_affect_hover_transparency", "is_active", "separated_from_lobby_scene"]:
						bc0.set(pname, bc1.get(pname))
					if bc0.get("lobby_manager") == null and is_instance_valid(_native_lobby_mgr):
						bc0.set("lobby_manager", _native_lobby_mgr)
					var ui_el1 = bc1.get("ui_element_to_affect")
					if ui_el1 == k1:
						bc0.set("ui_element_to_affect", k0)
					elif ui_el1 is Node and k1.is_ancestor_of(ui_el1):
						var rel_el : NodePath = k1.get_path_to(ui_el1)
						bc0.set("ui_element_to_affect", k0.get_node_or_null(rel_el))

			parent.add_child(k0)
			_slot0_kick_ctrl = k0
			_log("Slot 0 kick button cloned from array_kick[1] -> pos=%s" % str(k0.position))

	for idx in range(1, kick_arr.size()):
		if kick_arr[idx] is Control:
			_wire_kick_button_press(kick_arr[idx])
	if is_instance_valid(_slot0_kick_ctrl):
		_wire_kick_button_press(_slot0_kick_ctrl)

func on_lobby_player_list_updated(lui: Node, members: Array) -> void:
	if not phone_mode_enabled or not is_instance_valid(_slot0_kick_ctrl):
		return
	var kick_arr = lui.get("array_kick")
	if kick_arr is Array and kick_arr.size() >= 2 and kick_arr[1] is Control:
		_slot0_kick_ctrl.size = kick_arr[1].size
	_slot0_kick_ctrl.visible = (members.size() >= 1)
	if members.size() >= 1 and _slot0_kick_ctrl.get_child_count() > 0:
		var btn := _slot0_kick_ctrl.get_child(0)
		if btn is Button and btn.get_child_count() > 0:
			var bc := btn.get_child(0)
			bc.set("sub_alias", str(members[0]["steam_id"]))

func _hide_steam_and_discord_ui(lui: Node) -> void:
	var to_hide := [
		lui.get("ui_button_host"),
		lui.get("ui_button_leave"),
		lui.get("ui_copy_id"),
		lui.get("ui_join_with_id"),
		lui.get("ui_invite_friends"),
		lui.get("ui_search_for_lobbies"),
		lui.get("ui_friends_only_toggle"),
		lui.get("ui_player_limit"),
		lui.get("ui_checking_animation"),
		lui.get("ui_label_lobby_id_console"),
	]
	for node in to_hide:
		if node is CanvasItem:
			node.visible = false

	var cs := get_tree().current_scene
	if cs != null:
		var stack : Array = [cs]
		while not stack.is_empty():
			var n = stack.pop_back()
			var low : String = n.name.to_lower()
			if low.find("discord") != -1 or low.find("find players") != -1:
				if n is CanvasItem:
					n.visible = false
				continue
			if n is Label and n.text.to_lower().find("discord") != -1:
				n.visible = false
			for c in n.get_children():
				stack.append(c)

func _build_native_qr_panel(lui: Node) -> void:
	var home_ctrl = lui.get("ui_parent_lobby_home")
	if not (home_ctrl is Control):
		return
	if is_instance_valid(_native_qr_panel):
		_native_qr_panel.queue_free()

	var term_font : Font = null
	var green_col := Color(0.32, 0.96, 0.44, 1.0)
	var members_arr = lui.get("array_members")
	if members_arr is Array and members_arr.size() > 0 and members_arr[0] is Label:
		term_font = members_arr[0].get_theme_font("font")
		var fc : Color = members_arr[0].get_theme_color("font_color")
		if fc.g > 0.4:
			green_col = fc

	var top_y := -1.0
	var stack : Array = [home_ctrl]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is Label:
			var up : String = n.text.to_upper()
			if up.find("КРУПНОМУ") != -1 or up.find("HIGH ROLLER") != -1:
				top_y = _relative_pos_y(n, home_ctrl)
				break
		for c in n.get_children():
			stack.append(c)

	if top_y < 0.0 and members_arr is Array and members_arr.size() > 0 and members_arr[0] is Control:
		top_y = maxf(24.0, _relative_pos_y(members_arr[0], home_ctrl) - 36.0)
	if top_y < 0.0:
		top_y = 42.0

	_native_qr_panel = Control.new()
	_native_qr_panel.name = "PhoneMP_QR_Terminal"
	var psize : Vector2 = home_ctrl.size
	var qx : float = psize.x * 0.57 if psize.x >= 450.0 else 548.0
	var qw : float = psize.x * 0.37 if psize.x >= 450.0 else 356.0
	var qh : float = (psize.y * 0.68) if psize.y >= 300.0 else 340.0
	_native_qr_panel.position = Vector2(qx, top_y)
	_native_qr_panel.size = Vector2(qw, qh)
	home_ctrl.add_child(_native_qr_panel)
	_log("Native QR panel positioned at %s size=%s" % [str(_native_qr_panel.position), str(_native_qr_panel.size)])

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	vbox.add_theme_constant_override("separation", 8)
	_native_qr_panel.add_child(vbox)

	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.84, 1.0, 0.88, 1.0)
	st.border_color = green_col
	st.set_border_width_all(2)
	st.set_content_margin_all(4)
	frame.add_theme_stylebox_override("panel", st)
	vbox.add_child(frame)

	_native_qr_rect = TextureRect.new()
	_native_qr_rect.custom_minimum_size = Vector2(188, 188)
	_native_qr_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_native_qr_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_native_qr_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	frame.add_child(_native_qr_rect)

	_native_qr_url_label = Label.new()
	_native_qr_url_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if term_font:
		_native_qr_url_label.add_theme_font_override("font", term_font)
	_native_qr_url_label.add_theme_font_size_override("font_size", 16)
	_native_qr_url_label.add_theme_color_override("font_color", green_col)
	vbox.add_child(_native_qr_url_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	_native_qr_ip_btn = _make_terminal_btn(tr_mod("native_switch_ip"), term_font, green_col)
	_native_qr_ip_btn.pressed.connect(func():
		if lobby_ui:
			lobby_ui.cycle_ip()
	)
	btn_row.add_child(_native_qr_ip_btn)

	_native_qr_ref_btn = _make_terminal_btn(tr_mod("native_refresh"), term_font, green_col)
	_native_qr_ref_btn.pressed.connect(func():
		if lobby_ui:
			lobby_ui.refresh_ips()
	)
	btn_row.add_child(_native_qr_ref_btn)

	_refresh_native_qr()

func _make_terminal_btn(label_txt: String, term_font: Font, col: Color) -> Button:
	var b := Button.new()
	b.text = label_txt
	b.flat = true
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	if term_font:
		b.add_theme_font_override("font", term_font)
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(col.r, col.g, col.b, 0.8))
	b.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))
	b.add_theme_color_override("font_pressed_color", col)
	return b

func _on_ip_changed(_new_url: String) -> void:
	_refresh_native_qr()

func _refresh_native_qr() -> void:
	if not lobby_ui or not is_instance_valid(_native_qr_rect):
		return
	var url : String = lobby_ui.get_current_url()
	_native_qr_url_label.text = url
	if _qr_script:
		_native_qr_rect.texture = _qr_script.generate_texture(url, 8, 2, Color(0.01, 0.04, 0.02), Color(0.84, 1.0, 0.88))
	if is_instance_valid(_native_qr_ip_btn):
		_native_qr_ip_btn.text = tr_mod("native_switch_ip_idx") % lobby_ui.get_ip_index_info()

func sync_lobby_members() -> void:
	if not phone_mode_enabled:
		return
	GlobalSteam.LOBBY_MEMBERS = []
	GlobalVariables.steam_id_version_checked_array = []
	for p in players:
		var suffix := tr_mod("ready_tag") if bool(p.get("ready", false)) else ""
		GlobalSteam.LOBBY_MEMBERS.append({
			"steam_id": p["user_id"],
			"steam_name": str(p["name"]) + suffix,
		})
		GlobalVariables.steam_id_version_checked_array.append(p["user_id"])
	if is_instance_valid(_native_lobby_ui):
		_native_lobby_ui.UpdatePlayerList()
		_native_lobby_ui.CheckStartButton()

func kick_by_user_id(uid: int) -> void:
	if in_match:
		return
	var now := Time.get_ticks_msec()
	if now - _last_kick_msec < 120:
		return
	_last_kick_msec = now
	for i in range(players.size() - 1, -1, -1):
		if int(players[i]["user_id"]) == uid:
			var pid : int = int(players[i]["peer_id"])
			if pid > 0:
				server.send_json(pid, {"type": "kicked"})
			players.remove_at(i)
			break
	if lobby_ui:
		lobby_ui.refresh_players(players, _get_current_turn_socket())
	call_deferred("sync_lobby_members")
	_broadcast_state()

func start_match_from_lobby(lobby_ui_node: Node) -> void:
	if _starting_from_lobby or players.size() < 2:
		return
	_starting_from_lobby = true
	phone_mode_enabled = true

	var cust : Dictionary = GlobalVariables.stashed_match_customization_dictionary
	if cust.is_empty():
		cust = GlobalVariables.active_match_customization_dictionary
	if cust.is_empty():
		cust = GlobalVariables.debug_match_customization
	GlobalVariables.active_match_customization_dictionary = cust.duplicate(true)

	var num_rounds := int(GlobalVariables.active_match_customization_dictionary.get("number_of_rounds", 3))
	var skip_intro_flag := bool(GlobalVariables.active_match_customization_dictionary.get("skipping_intro", false))
	_prepare_match_globals(num_rounds, skip_intro_flag)

	if lobby_ui_node and lobby_ui_node.has_method("SetupMainSceneLoad"):
		lobby_ui_node.SetupMainSceneLoad()
	await get_tree().create_timer(3.8, false).timeout
	_starting_from_lobby = false
	get_tree().change_scene_to_file("res://multiplayer/scenes/mp_main.tscn")

func _prepare_match_globals(rounds: int, skip_intro: bool) -> void:
	match_rounds = clampi(rounds, 1, 3)
	match_skip_intro = skip_intro
	phone_mode_enabled = true
	in_match = true
	_match_attached = false
	_in_outro = false
	_intermed = null
	phone_hover_parent = null

	GlobalVariables.mp_debugging = true
	GlobalVariables.timeouts_enabled = false
	GlobalVariables.skipping_intro = match_skip_intro
	GlobalVariables.debug_round_index_to_end_game_at = match_rounds - 1
	if GlobalVariables.active_match_customization_dictionary.is_empty():
		GlobalVariables.active_match_customization_dictionary = GlobalVariables.debug_match_customization.duplicate(true)
	GlobalVariables.active_match_customization_dictionary["number_of_rounds"] = match_rounds
	GlobalVariables.active_match_customization_dictionary["skipping_intro"] = match_skip_intro

	var sockets : Array = [1, 3] if players.size() == 2 else [0, 1, 2, 3]
	for i in range(players.size()):
		players[i]["socket"] = sockets[i]
		players[i]["held_item_id"] = 0

	if players.size() > 0:
		GlobalSteam.HOST_ID = players[0]["user_id"]
		GlobalSteam.STEAM_ID = players[0]["user_id"]

	if lobby_ui:
		lobby_ui.set_in_match(true)
		lobby_ui.set_camera_overview(false)
		lobby_ui.refresh_players(players, -1)
	_broadcast_state()

func _start_headless_match(rounds: int, skip_intro: bool) -> void:
	if players.size() < 2:
		return
	GlobalVariables.active_match_customization_dictionary = GlobalVariables.debug_match_customization.duplicate(true)
	_prepare_match_globals(rounds, skip_intro)
	_log("Starting mp_main.tscn (headless autostart) with %d players (%d rounds)" % [players.size(), match_rounds])
	var err := get_tree().change_scene_to_file("res://multiplayer/scenes/mp_main.tscn")
	_log("change_scene_to_file err=" + str(err))

func _on_toggle_camera_requested() -> void:
	if in_match and camera_director:
		camera_director.toggle_overview()
		if lobby_ui:
			lobby_ui.set_camera_overview(camera_director.is_overview())
		_update_hud()

func _on_skip_turn_requested() -> void:
	force_skip_current_turn()

func force_skip_current_turn() -> void:
	if not in_match or not is_instance_valid(_intermed):
		return
	var gs = _intermed.game_state
	var rm = _intermed.roundManager
	if gs == null or rm == null:
		return
	if bool(gs.MAIN_item_grabbing_in_progress) or bool(gs.MAIN_shotgun_loading_in_progress) or bool(gs.MAIN_running_win_routine):
		if lobby_ui:
			lobby_ui.set_status_notice(tr_mod("skip_busy_phase"))
		return

	var cur_socket : int = int(gs.MAIN_active_current_turn_socket)
	var cur_prop = _get_prop(cur_socket)
	if cur_prop != null and (bool(cur_prop.is_holding_shotgun) or bool(cur_prop.is_viewing_jammer) or bool(cur_prop.is_stealing_item)):
		if lobby_ui:
			lobby_ui.set_status_notice(tr_mod("skip_wait_action"))
		return

	_clear_phone_hover(cur_prop)
	clear_secrets("chamber")
	gs.StopTimeoutForSocket("item distribution", cur_socket)
	gs.StopTimeoutForSocket("turn", cur_socket)
	if is_instance_valid(_intermed.instance_handler):
		for prop in _intermed.instance_handler.instance_property_array:
			prop.has_turn = false
			prop.permissions.SetMainPermission(false)
			prop.permissions.SetItemPermissions(false)
	var next_s : int = int(rm.GetNextTurn_Socket(cur_socket))
	_log("Force skipping turn from socket %d -> %d" % [cur_socket, next_s])
	rm.MainRoutine_PassTurn(next_s)
	if lobby_ui:
		lobby_ui.toggle_overlay(false)
	_broadcast_state()

func _on_restart_match_requested() -> void:
	if players.size() < 2:
		return
	_log("Restarting match with %d players" % players.size())
	_censor_token += 1
	if is_instance_valid(_hover_cam_tween):
		_hover_cam_tween.kill()
		_hover_cam_tween = null
	_hide_censor_plane_3d()
	if camera_director:
		camera_director.detach()
	clear_secrets("all")
	_prepare_match_globals(match_rounds, match_skip_intro)
	get_tree().change_scene_to_file("res://multiplayer/scenes/mp_main.tscn")

func _on_return_to_lobby_requested() -> void:
	phone_mode_enabled = true
	GlobalSteam.ONLINE = true
	_on_match_ended()
	get_tree().change_scene_to_file("res://multiplayer/scenes/mp_lobby.tscn")

func _on_match_ended() -> void:
	in_match = false
	_match_attached = false
	_in_outro = false
	_starting_from_lobby = false
	_intermed = null
	phone_hover_parent = null
	_censor_token += 1
	if is_instance_valid(_hover_cam_tween):
		_hover_cam_tween.kill()
		_hover_cam_tween = null
	_hide_censor_plane_3d()
	if camera_director:
		camera_director.detach()
	for p in players:
		p["ready"] = false
		p["socket"] = -1
		p["held_item_id"] = 0
	if lobby_ui:
		lobby_ui.set_in_match(false)
		lobby_ui.set_camera_overview(false)
		lobby_ui.refresh_players(players, -1)
	clear_secrets("all")
	_broadcast_state()

func get_match_players() -> Array[Dictionary]:
	return players

func _get_current_turn_socket() -> int:
	if in_match and is_instance_valid(_intermed) and is_instance_valid(_intermed.game_state):
		return int(_intermed.game_state.MAIN_active_current_turn_socket)
	return -1

func get_player_name_by_user_id(uid: int) -> String:
	if uid <= 0:
		return "N/A"
	for p in players:
		if int(p["user_id"]) == uid:
			return str(p["name"])
	if is_instance_valid(_intermed) and is_instance_valid(_intermed.instance_handler):
		for prop in _intermed.instance_handler.instance_property_array:
			if is_instance_valid(prop) and int(prop.user_id) == uid:
				return str(prop.user_name)
	return "N/A"

func on_outro_started() -> void:
	_log("on_outro_started -> hiding turn HUD for match results")
	_in_outro = true
	_hide_censor_plane_3d()
	if camera_director:
		camera_director.detach()
	if lobby_ui:
		lobby_ui.set_hud_text("")

func on_match_ready(scene_root: Node, intermed: Node) -> void:
	_intermed = intermed
	_match_attached = true
	_in_outro = false
	phone_hover_parent = null
	camera_director.attach_to_match(scene_root, intermed)
	_update_hud()
	if lobby_ui:
		lobby_ui.refresh_players(players, _get_current_turn_socket())
	_broadcast_state()
	_log("Attached to mp_main scene! intermed=" + str(intermed))

func on_item_grabbing_started() -> void:
	_log("on_item_grabbing_started")
	phone_hover_parent = null
	clear_secrets("all")
	if camera_director:
		camera_director.enter_overview(false)
	_update_hud()
	_broadcast_state()
	call_deferred("_hide_pc_prompts_after_delay")

func _hide_pc_prompts_after_delay() -> void:
	await get_tree().create_timer(1.25, false).timeout
	if not in_match or not is_instance_valid(_intermed) or not is_instance_valid(_intermed.instance_handler):
		return
	if lobby_ui and lobby_ui.is_overlay_visible():
		return
	for p in _intermed.instance_handler.instance_property_array:
		if p.cursor:
			p.cursor.SetCursor(false, false)
		if p.item_manager and p.item_manager.bp_item_distribution:
			p.item_manager.bp_item_distribution.visible = false

func on_load_shotgun_started() -> void:
	_log("on_load_shotgun_started")
	phone_hover_parent = null
	clear_secrets("all")
	if camera_director:
		camera_director.fly_to_shell_sequence()
	_update_hud(tr_mod("hud_loading"))
	_broadcast_state()

func on_turn_passed(to_socket: int) -> void:
	_log("on_turn_passed -> socket " + str(to_socket))
	phone_hover_parent = null
	if is_instance_valid(_hover_cam_tween):
		_hover_cam_tween.kill()
		_hover_cam_tween = null
	if is_instance_valid(_intermed) and is_instance_valid(_intermed.game_state):
		_intermed.game_state.MAIN_shotgun_loading_in_progress = false
	if camera_director:
		camera_director.fly_to_socket(to_socket)
	var turn_name := ""
	for p in players:
		if int(p["socket"]) == to_socket:
			turn_name = str(p["name"])
			break
	if turn_name != "":
		_update_hud(tr_mod("hud_turn") % turn_name)
	else:
		_update_hud()
	if lobby_ui and lobby_ui.is_overlay_visible():
		lobby_ui.refresh_players(players, to_socket)
	_broadcast_state()

func on_item_grabbed(socket_number: int, item_id: int) -> void:
	for p in players:
		if p["socket"] == socket_number:
			p["held_item_id"] = item_id
			break
	_broadcast_state()

func on_item_placed(socket_number: int) -> void:
	for p in players:
		if p["socket"] == socket_number:
			p["held_item_id"] = 0
			break
	_broadcast_state()

func send_secret_to_socket(socket_number: int, kind: String, shell: String, shell_index: int = -1) -> void:
	for p in players:
		if p["socket"] == socket_number and int(p["peer_id"]) > 0:
			server.send_json(int(p["peer_id"]), {
				"type": "secret",
				"kind": kind,
				"shell": shell,
				"shell_index": shell_index,
				"lang": current_lang(),
			})
			return

func clear_secrets(scope: String = "all") -> void:
	if server:
		server.broadcast_json({"type": "clear_secret", "scope": scope})

func _update_hud(override_txt: String = "") -> void:
	if not lobby_ui:
		return
	if _in_outro:
		lobby_ui.set_hud_text("")
		return
	if is_instance_valid(_intermed) and is_instance_valid(_intermed.game_state) and bool(_intermed.game_state.MAIN_running_win_routine):
		lobby_ui.set_hud_text("")
		return
	if override_txt != "":
		lobby_ui.set_hud_text(override_txt)
		return
	var turn_txt := ""
	if is_instance_valid(_intermed) and is_instance_valid(_intermed.game_state):
		var gs = _intermed.game_state
		if gs.MAIN_item_grabbing_in_progress:
			turn_txt = tr_mod("hud_items")
		elif gs.MAIN_shotgun_loading_in_progress:
			turn_txt = tr_mod("hud_loading")
		else:
			var cur_s : int = gs.MAIN_active_current_turn_socket
			for p in players:
				if p["socket"] == cur_s:
					turn_txt = tr_mod("hud_turn") % str(p["name"])
					break
	lobby_ui.set_hud_text(turn_txt)

func _on_client_connected(peer_id: int) -> void:
	server.send_json(peer_id, {
		"type": "state",
		"session_id": session_id,
		"lang": current_lang(),
		"joined": false,
		"in_match": in_match,
	})

func _on_client_disconnected(peer_id: int) -> void:
	if in_match:
		for p in players:
			if int(p["peer_id"]) == peer_id:
				p["peer_id"] = -1
				break
		if lobby_ui:
			lobby_ui.refresh_players(players, _get_current_turn_socket())
	else:
		for i in range(players.size() - 1, -1, -1):
			if int(players[i]["peer_id"]) == peer_id:
				players.remove_at(i)
				break
		if lobby_ui:
			lobby_ui.refresh_players(players, -1)
		sync_lobby_members()
		_broadcast_state()

func _on_ws_message(peer_id: int, msg: Dictionary) -> void:
	var mtype : String = str(msg.get("type", ""))
	match mtype:
		"join":
			_handle_join(peer_id, str(msg.get("name", "")), str(msg.get("client_id", "")))
		"ready":
			var p : Dictionary = _find_player_by_peer(peer_id)
			if not p.is_empty() and not in_match:
				p["ready"] = bool(msg.get("ready", false))
				if lobby_ui:
					lobby_ui.refresh_players(players, -1)
				sync_lobby_members()
				_broadcast_state()
		"grab_item":
			_handle_grab_item(peer_id)
		"place_item":
			_handle_place_item(peer_id, int(msg.get("grid_index", -1)))
		"hover_item":
			_handle_hover_item(peer_id, int(msg.get("item_socket", -1)), int(msg.get("grid_index", -1)))
		"pickup_shotgun":
			_handle_pickup_shotgun(peer_id)
		"aim":
			_handle_aim(peer_id, int(msg.get("target_socket", -1)))
		"shoot":
			_handle_shoot(peer_id, int(msg.get("target_socket", -1)))
		"use_item":
			_handle_use_item(
				peer_id,
				int(msg.get("item_socket", -1)),
				int(msg.get("grid_index", -1)),
				int(msg.get("item_id", -1)),
				bool(msg.get("stealing", false))
			)
		"jammer_target":
			_handle_jammer_target(peer_id, int(msg.get("target_socket", -1)))
		"look":
			_handle_look(peer_id, str(msg.get("direction", "forward")))

func _handle_join(peer_id: int, raw_name: String, client_id: String = "") -> void:
	var clean := raw_name.strip_edges().substr(0, 16)
	if clean == "":
		server.send_json(peer_id, {"type": "error", "message": tr_mod("err_enter_name")})
		return

	var existing_idx := -1
	for i in range(players.size()):
		var p : Dictionary = players[i]
		if int(p["peer_id"]) == peer_id or (client_id != "" and str(p.get("client_id", "")) == client_id):
			existing_idx = i
			break

	if existing_idx != -1:
		var p : Dictionary = players[existing_idx]
		var old_pid : int = int(p["peer_id"])
		if old_pid > 0 and old_pid != peer_id:
			server.close_peer(old_pid)
		p["peer_id"] = peer_id
		if client_id != "":
			p["client_id"] = client_id
		if not in_match:
			var final_existing := clean
			var suf_existing := 2
			while _name_taken_except(final_existing, existing_idx):
				final_existing = clean.substr(0, 13) + " " + str(suf_existing)
				suf_existing += 1
			p["name"] = final_existing
		if lobby_ui:
			lobby_ui.refresh_players(players, _get_current_turn_socket())
		sync_lobby_members()
		_broadcast_state()
		return

	for i in range(players.size()):
		var p : Dictionary = players[i]
		if str(p["name"]).to_upper() == clean.to_upper() and int(p["peer_id"]) == -1:
			p["peer_id"] = peer_id
			if client_id != "":
				p["client_id"] = client_id
			if lobby_ui:
				lobby_ui.refresh_players(players, _get_current_turn_socket())
			sync_lobby_members()
			_broadcast_state()
			return

	if in_match:
		server.send_json(peer_id, {"type": "error", "message": tr_mod("err_match_running")})
		return
	if players.size() >= 4:
		server.send_json(peer_id, {"type": "error", "message": tr_mod("err_table_full")})
		return

	var final_name := clean
	var suffix := 2
	while _name_taken_except(final_name, -1):
		final_name = clean.substr(0, 13) + " " + str(suffix)
		suffix += 1

	var uid := _next_user_id
	_next_user_id += 1
	players.append({
		"peer_id": peer_id,
		"user_id": uid,
		"client_id": client_id,
		"name": final_name,
		"ready": false,
		"socket": -1,
		"held_item_id": 0,
	})
	if lobby_ui:
		lobby_ui.refresh_players(players, -1)
	sync_lobby_members()
	_broadcast_state()
	_log("Joined: %s (cid=%s, total=%d, autostart=%s)" % [final_name, client_id, players.size(), OS.get_environment("SDM_AUTOSTART")])
	if OS.get_environment("SDM_AUTOSTART") == "1" and players.size() >= 2 and not in_match:
		call_deferred("_start_headless_match", 1, true)

func _name_taken_except(n: String, skip_idx: int) -> bool:
	var up := n.to_upper()
	for i in range(players.size()):
		if i == skip_idx:
			continue
		if str(players[i]["name"]).to_upper() == up:
			return true
	return false

func _find_player_by_peer(peer_id: int) -> Dictionary:
	for p in players:
		if int(p["peer_id"]) == peer_id:
			return p
	return {}

func _get_prop(socket_num: int):
	if not is_instance_valid(_intermed) or not is_instance_valid(_intermed.instance_handler):
		return null
	for prop in _intermed.instance_handler.instance_property_array:
		if prop.socket_number == socket_num:
			return prop
	return null

func _pipe_client_packet(packet: Dictionary) -> void:
	if not is_instance_valid(_intermed) or not is_instance_valid(_intermed.packets):
		return
	_intermed.packets.PipeData(packet)
	_broadcast_state()

func _handle_grab_item(peer_id: int) -> void:
	var p : Dictionary = _find_player_by_peer(peer_id)
	if p.is_empty() or not in_match: return
	var prop = _get_prop(p["socket"])
	if prop == null or not prop.is_grabbing_items or prop.is_holding_item_to_place: return
	_pipe_client_packet({
		"packet category": "MP_PacketVerification",
		"packet alias": "grab item request",
		"sent_from": "client",
		"packet_id": 17,
		"sent_from_socket": p["socket"],
	})

func _handle_place_item(peer_id: int, grid_index: int) -> void:
	var p : Dictionary = _find_player_by_peer(peer_id)
	if p.is_empty() or not in_match or grid_index < 0 or grid_index > 7: return
	var prop = _get_prop(p["socket"])
	if prop == null or not prop.is_grabbing_items or not prop.is_holding_item_to_place: return
	if prop.user_inventory[grid_index] != {}: return
	_pipe_client_packet({
		"packet category": "MP_PacketVerification",
		"packet alias": "place item request",
		"sent_from": "client",
		"packet_id": 19,
		"sent_from_socket": p["socket"],
		"local_grid_index": grid_index,
	})

func _handle_hover_item(peer_id: int, item_socket: int, grid_index: int) -> void:
	var p : Dictionary = _find_player_by_peer(peer_id)
	if p.is_empty() or not in_match or not is_instance_valid(_intermed):
		return
	var prop = _get_prop(p["socket"])
	if prop == null or not prop.has_turn:
		return

	if grid_index < 0 or grid_index > 7 or item_socket < 0:
		_clear_phone_hover(prop)
		_pan_fp_return_home(prop)
		return

	var gs = _intermed.game_state
	var item_inst = null
	if gs != null and gs.MAIN_inventory_by_socket.has(item_socket):
		var slot_dict : Dictionary = gs.MAIN_inventory_by_socket[item_socket][grid_index]
		if not slot_dict.is_empty() and slot_dict.has("item_instance"):
			item_inst = slot_dict["item_instance"]
	if not is_instance_valid(item_inst) and item_socket == int(p["socket"]) and grid_index < prop.user_inventory_instance_array.size():
		item_inst = prop.user_inventory_instance_array[grid_index]
	if not is_instance_valid(item_inst):
		return

	var pickup_ind = null
	var int_branch = null
	for ch in item_inst.get_children():
		if ch is MP_PickupIndicator:
			pickup_ind = ch
		elif ch is MP_InteractionBranch:
			int_branch = ch
	if pickup_ind == null:
		return

	if int_branch != null:
		int_branch.interactionAllowed = true
		int_branch.interactionInvalid = false
	pickup_ind.lerping_on_hover = true
	pickup_ind.interactionInvalid = false

	var col_target = pickup_ind.get("collider")
	if col_target == null or not is_instance_valid(col_target):
		col_target = item_inst
		pickup_ind.set("collider", item_inst)

	_intermed.intermed_properties = prop
	_intermed.intermed_description = prop.description
	phone_hover_parent = col_target
	_intermed.intermed_activeParent = phone_hover_parent

	if prop.is_active and prop.cam and not prop.is_holding_shotgun and item_inst is Node3D:
		_pan_fp_to_item(prop, item_inst)

func _find_cam_socket(cm: Node, sock_name: String):
	for s in cm.socketArray:
		if s.socketName == sock_name:
			return s
	return null

func _pan_fp_to_item(prop: Node, item_inst: Node3D) -> void:
	var cm = prop.cam
	var sock_name := "steal item view" if bool(prop.is_stealing_item) else "home"
	var base_sock = _find_cam_socket(cm, sock_name)
	if base_sock == null:
		base_sock = _find_cam_socket(cm, "home")
	if base_sock == null:
		return

	var old_pos : Vector3 = cm.obj.transform.origin
	var old_rot : Vector3 = cm.obj.rotation_degrees
	cm.obj.transform.origin = base_sock.pos
	cm.obj.rotation_degrees = base_sock.rot
	var eye_pos : Vector3 = cm.cam.global_transform.origin
	var rel_cam_basis : Basis = cm.obj.global_transform.basis.orthonormalized().inverse() * cm.cam.global_transform.basis.orthonormalized()
	cm.obj.transform.origin = old_pos
	cm.obj.rotation_degrees = old_rot

	var aim_world : Vector3 = item_inst.global_position + Vector3(0.0, 0.04, 0.0)
	var look_dir : Vector3 = aim_world - eye_pos
	if look_dir.length_squared() < 0.0001:
		return
	var world_basis : Basis = Basis.looking_at(look_dir.normalized(), Vector3.UP)
	var desired_obj_world : Basis = world_basis * rel_cam_basis.inverse()
	var obj_parent = cm.obj.get_parent()
	var local_basis : Basis = desired_obj_world
	if obj_parent is Node3D:
		var p_node : Node3D = obj_parent
		local_basis = p_node.global_transform.basis.orthonormalized().inverse() * desired_obj_world
	var item_euler : Vector3 = local_basis.get_euler(cm.obj.rotation_order)

	var rx := rad_to_deg(lerp_angle(deg_to_rad(float(base_sock.rot.x)), item_euler.x, 0.65))
	var ry := rad_to_deg(lerp_angle(deg_to_rad(float(base_sock.rot.y)), item_euler.y, 0.70))
	var rz : float = float(base_sock.rot.z)
	var target_rot := Vector3(rx, ry, rz)
	var target_fov := maxf(38.0, float(base_sock.fov) - 5.0)

	var cur_rot : Vector3 = cm.obj.rotation_degrees
	var safe_rot := Vector3(
		cur_rot.x + wrapf(target_rot.x - cur_rot.x, -180.0, 180.0),
		cur_rot.y + wrapf(target_rot.y - cur_rot.y, -180.0, 180.0),
		cur_rot.z + wrapf(target_rot.z - cur_rot.z, -180.0, 180.0)
	)
	cm.moving = false
	if is_instance_valid(_hover_cam_tween):
		_hover_cam_tween.kill()
	_hover_cam_tween = create_tween()
	_hover_cam_tween.set_parallel(true)
	_hover_cam_tween.set_trans(Tween.TRANS_SINE)
	_hover_cam_tween.set_ease(Tween.EASE_OUT)
	_hover_cam_tween.tween_property(cm.obj, "transform:origin", base_sock.pos, 0.28)
	_hover_cam_tween.tween_property(cm.obj, "rotation_degrees", safe_rot, 0.28)
	_hover_cam_tween.tween_property(cm.cam, "fov", target_fov, 0.28)

func _pan_fp_return_home(prop: Node) -> void:
	if not is_instance_valid(prop) or not prop.is_active or prop.cam == null:
		return
	if prop.is_holding_shotgun or prop.is_interacting_with_item or prop.is_viewing_jammer:
		return
	var cm = prop.cam
	var sock_name := "steal item view" if bool(prop.is_stealing_item) else "home"
	var base_sock = _find_cam_socket(cm, sock_name)
	if base_sock == null:
		base_sock = _find_cam_socket(cm, "home")
	if base_sock == null:
		return

	var cur_rot : Vector3 = cm.obj.rotation_degrees
	var target_rot : Vector3 = base_sock.rot
	var safe_rot := Vector3(
		cur_rot.x + wrapf(target_rot.x - cur_rot.x, -180.0, 180.0),
		cur_rot.y + wrapf(target_rot.y - cur_rot.y, -180.0, 180.0),
		cur_rot.z + wrapf(target_rot.z - cur_rot.z, -180.0, 180.0)
	)
	cm.moving = false
	if is_instance_valid(_hover_cam_tween):
		_hover_cam_tween.kill()
	_hover_cam_tween = create_tween()
	_hover_cam_tween.set_parallel(true)
	_hover_cam_tween.set_trans(Tween.TRANS_SINE)
	_hover_cam_tween.set_ease(Tween.EASE_OUT)
	_hover_cam_tween.tween_property(cm.obj, "transform:origin", base_sock.pos, 0.28)
	_hover_cam_tween.tween_property(cm.obj, "rotation_degrees", safe_rot, 0.28)
	_hover_cam_tween.tween_property(cm.cam, "fov", float(base_sock.fov), 0.28)

func _handle_pickup_shotgun(peer_id: int) -> void:
	var p : Dictionary = _find_player_by_peer(peer_id)
	if p.is_empty() or not in_match: return
	var prop = _get_prop(p["socket"])
	if prop == null or not prop.has_turn or prop.is_holding_shotgun: return
	if is_instance_valid(_hover_cam_tween):
		_hover_cam_tween.kill()
		_hover_cam_tween = null
	_clear_phone_hover(prop)
	prop.permissions.SetMainPermission(false)
	prop.permissions.SetItemPermissions(false)
	_pipe_client_packet({
		"packet category": "MP_PacketVerification",
		"packet alias": "pickup shotgun request",
		"sent_from": "client",
		"packet_id": 10,
		"sent_from_socket": p["socket"],
	})

func _handle_aim(peer_id: int, target_socket: int) -> void:
	var p : Dictionary = _find_player_by_peer(peer_id)
	if p.is_empty() or not in_match: return
	var prop = _get_prop(p["socket"])
	if prop == null or not prop.is_holding_shotgun: return
	var dir : String = prop.GetDirection(p["socket"], target_socket)
	if dir == "": return
	prop.look_manager.checking = false
	prop.look_manager.LookAtDirection(dir)
	if prop.is_active and prop.cam:
		_pan_fp_aim_camera(prop.cam, dir)
	_pipe_client_packet({
		"packet category": "MP_PacketVerification",
		"packet alias": "look at user request",
		"sent_from": "client",
		"packet_id": 15,
		"sent_from_socket": p["socket"],
		"direction_to_look": dir,
	})

func _pan_fp_aim_camera(cm: Node, dir: String) -> void:
	var sel_sock = null
	var opp_sock = null
	var opp_name := "opponent " + dir
	for s in cm.socketArray:
		if s.socketName == "select opponent":
			sel_sock = s
		elif s.socketName == opp_name:
			opp_sock = s
	if sel_sock == null:
		return
	var target_pos : Vector3 = sel_sock.pos
	var target_fov : float = sel_sock.fov
	var target_rot : Vector3 = sel_sock.rot
	if dir != "self" and opp_sock != null:
		var rx := rad_to_deg(lerp_angle(deg_to_rad(sel_sock.rot.x), deg_to_rad(opp_sock.rot.x), 0.45))
		var ry := rad_to_deg(lerp_angle(deg_to_rad(sel_sock.rot.y), deg_to_rad(opp_sock.rot.y), 0.5))
		var rz := rad_to_deg(lerp_angle(deg_to_rad(sel_sock.rot.z), deg_to_rad(opp_sock.rot.z), 0.45))
		target_rot = Vector3(rx, ry, rz)
	elif dir == "self":
		target_rot = Vector3(sel_sock.rot.x - 8.0, sel_sock.rot.y, sel_sock.rot.z)
	var cur_rot : Vector3 = cm.obj.rotation_degrees
	var safe_rot := Vector3(
		cur_rot.x + wrapf(target_rot.x - cur_rot.x, -180.0, 180.0),
		cur_rot.y + wrapf(target_rot.y - cur_rot.y, -180.0, 180.0),
		cur_rot.z + wrapf(target_rot.z - cur_rot.z, -180.0, 180.0)
	)
	cm.moving = false
	var tw := create_tween()
	tw.set_parallel(true)
	tw.set_trans(Tween.TRANS_SINE)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(cm.obj, "transform:origin", target_pos, 0.35)
	tw.tween_property(cm.obj, "rotation_degrees", safe_rot, 0.35)
	tw.tween_property(cm.cam, "fov", target_fov, 0.35)

func _handle_shoot(peer_id: int, target_socket: int) -> void:
	var p : Dictionary = _find_player_by_peer(peer_id)
	if p.is_empty() or not in_match: return
	var prop = _get_prop(p["socket"])
	if prop == null or not prop.is_holding_shotgun or not prop.has_turn: return
	_clear_phone_hover(prop)
	clear_secrets("chamber")
	var dir : String = prop.GetDirection(p["socket"], target_socket)
	if dir != "":
		prop.look_manager.LookAtDirection(dir)
	_pipe_client_packet({
		"packet category": "MP_PacketVerification",
		"packet alias": "shoot user request",
		"sent_from": "client",
		"packet_id": 12,
		"sent_from_socket": p["socket"],
		"socket_to_shoot": target_socket,
	})

func _count_stealable_items_for(prop: Node, cached_raw_inv = null) -> int:
	if prop == null or not is_instance_valid(prop) or prop.intermediary == null or not is_instance_valid(_intermed) or _intermed.game_state == null or not is_instance_valid(_intermed.instance_handler):
		return 0
	var gs = _intermed.game_state
	if not (gs.MAIN_inventory_by_socket is Array) or gs.MAIN_inventory_by_socket.size() < 4:
		return 0
	var raw_inv = cached_raw_inv if (cached_raw_inv is Array) else gs.GetPropertyInvalidItems(prop)
	if not (raw_inv is Array):
		return 0
	var cnt := 0
	for op_prop in _intermed.instance_handler.instance_property_array:
		if op_prop == null or not is_instance_valid(op_prop) or int(op_prop.socket_number) == int(prop.socket_number):
			continue
		var sock_idx : int = int(op_prop.socket_number)
		if sock_idx < 0 or sock_idx >= gs.MAIN_inventory_by_socket.size():
			continue
		var sock_slots = gs.MAIN_inventory_by_socket[sock_idx]
		if not (sock_slots is Array):
			continue
		for slot_dict in sock_slots:
			if slot_dict is Dictionary and not slot_dict.is_empty():
				var iid : int = int(slot_dict.get("item_id", 0))
				if iid <= 0 or iid == 8:
					continue
				if iid < raw_inv.size() and bool(raw_inv[iid]):
					continue
				cnt += 1
	return cnt

func _get_invalid_item_ids(prop: Node) -> Array:
	var out : Array = []
	if prop == null or not is_instance_valid(prop) or prop.intermediary == null or not is_instance_valid(_intermed) or _intermed.game_state == null:
		return out
	var gs = _intermed.game_state
	if not (gs.MAIN_inventory_by_socket is Array) or gs.MAIN_inventory_by_socket.size() < 4:
		return out
	var raw_inv = gs.GetPropertyInvalidItems(prop)
	if not (raw_inv is Array):
		return out
	var inv_bools : Array = raw_inv.duplicate()
	if not bool(prop.is_stealing_item) and inv_bools.size() > 8:
		if _count_stealable_items_for(prop, raw_inv) == 0:
			inv_bools[8] = true
	for item_id in range(1, inv_bools.size()):
		if bool(inv_bools[item_id]):
			out.append(item_id)
	return out

func _handle_use_item(peer_id: int, item_socket: int, grid_index: int, item_id: int, stealing: bool) -> void:
	var p : Dictionary = _find_player_by_peer(peer_id)
	if p.is_empty() or not in_match: return
	var prop = _get_prop(p["socket"])
	if prop == null or not prop.has_turn: return
	if stealing and item_id == 8:
		_broadcast_state()
		return
	var invalid_ids : Array = _get_invalid_item_ids(prop)
	if item_id in invalid_ids:
		_log("Blocked invalid item usage item_id=%d (stealing=%s)" % [item_id, str(stealing)])
		_broadcast_state()
		return
	if is_instance_valid(_hover_cam_tween):
		_hover_cam_tween.kill()
		_hover_cam_tween = null
	_clear_phone_hover(prop)
	if item_id == 5 or item_id == 9:
		clear_secrets("chamber")
	prop.permissions.SetMainPermission(false)
	_pipe_client_packet({
		"packet category": "MP_PacketVerification",
		"packet alias": "interact with item request",
		"sent_from": "client",
		"packet_id": 22,
		"item_socket_number": item_socket,
		"local_grid_index": grid_index,
		"item_id": item_id,
		"stealing_item": stealing,
		"sent_from_socket": p["socket"],
	})

func _handle_jammer_target(peer_id: int, target_socket: int) -> void:
	var p : Dictionary = _find_player_by_peer(peer_id)
	if p.is_empty() or not in_match: return
	var prop = _get_prop(p["socket"])
	if prop == null or not prop.is_viewing_jammer or not prop.has_turn: return
	_pipe_client_packet({
		"packet category": "MP_PacketVerification",
		"packet alias": "secondary item interaction request",
		"sent_from": "client",
		"packet_id": 24,
		"sent_from_socket": p["socket"],
		"item_id": 3,
		"has_exit_animation": true,
		"item_selected_socket_number": target_socket,
		"item_selected_local_grid_index": 0,
	})

func _handle_look(peer_id: int, direction: String) -> void:
	if direction not in ["left", "forward", "right", "self"]:
		return
	var p : Dictionary = _find_player_by_peer(peer_id)
	if p.is_empty() or not in_match: return
	var prop = _get_prop(p["socket"])
	if prop == null or prop.health_current <= 0: return
	if not prop.has_turn and not prop.is_grabbing_items:
		prop.look_manager.LookAtDirection(direction)

func _clear_phone_hover(prop: Node) -> void:
	phone_hover_parent = null
	if is_instance_valid(_intermed):
		_intermed.intermed_activeParent = null
	if is_instance_valid(prop) and prop.description:
		prop.description.started = false
		prop.description.EndLerp()

func _is_hp_visible_on_screen(prop: Node) -> bool:
	if prop == null or not is_instance_valid(prop) or prop.intermediary == null:
		return false
	var hp : int = int(prop.health_current)
	if hp >= 100 or int(prop.health_on_round_start) <= 0:
		return false
	var hc = prop.health_counter
	if hc == null or not is_instance_valid(hc):
		return false
	if hc.ui_led_parent != null and hc.ui_led_parent.visible:
		if hc.ui_charge_array_temp is Array and hc.ui_charge_array_temp.size() > 0 and hc.ui_charge_array_temp[0].visible:
			return true
	if hp == 0 and not (hc.ui_round_indicator_base != null and hc.ui_round_indicator_base.visible) and not (hc.ui_parent_winner != null and hc.ui_parent_winner.visible):
		return true
	return false

func _broadcast_state() -> void:
	if server == null:
		return
	if not in_match or not is_instance_valid(_intermed):
		var pub_players := []
		for p in players:
			pub_players.append({"name": p["name"], "ready": p["ready"]})
		for p in players:
			if int(p["peer_id"]) > 0:
				server.send_json(int(p["peer_id"]), {
					"type": "state",
					"session_id": session_id,
					"lang": current_lang(),
					"joined": true,
					"in_match": false,
					"me": {"name": p["name"], "ready": p["ready"]},
					"players": pub_players,
				})
		return

	var gs = _intermed.game_state
	var cur_turn_socket : int = gs.MAIN_active_current_turn_socket if gs else -1
	var items_to_grab : int = gs.MAIN_active_num_of_items_to_grab if gs else 0

	var all_p := []
	var by_socket := {}
	for p in players:
		var prop = _get_prop(p["socket"])
		if prop != null and is_instance_valid(prop) and prop.intermediary != null and bool(prop.is_stealing_item) and _count_stealable_items_for(prop) == 0:
			_log("Auto-exiting Adrenaline softlock for socket " + str(prop.socket_number))
			prop.is_stealing_item = false
			prop.is_on_secondary_interaction = false
			prop.is_interacting_with_item = false
			prop.has_turn = true
			prop.SetAdrenalineControllerPrompts(false)
			if prop.permissions:
				prop.permissions.SetItemPermissions(true, false)
			if prop.cam:
				prop.cam.BeginLerp("home")
			if is_instance_valid(_intermed.filter):
				_intermed.filter.PanLowPass_In()
		var inv := []
		for idx in 8:
			if prop != null and idx < prop.user_inventory.size() and prop.user_inventory[idx] != {}:
				inv.append({"item_id": int(prop.user_inventory[idx].get("item_id", 0))})
			else:
				inv.append({})
		var pdata := {
			"name": p["name"],
			"socket": p["socket"],
			"hp": int(prop.health_current) if prop else 0,
			"hp_visible": _is_hp_visible_on_screen(prop),
			"is_jammed": bool(prop.is_jammed) if prop else false,
			"has_turn": bool(prop.has_turn) if prop else false,
			"is_grabbing_items": bool(prop.is_grabbing_items) if prop else false,
			"is_holding_item_to_place": bool(prop.is_holding_item_to_place) if prop else false,
			"held_item_id": int(p.get("held_item_id", 0)),
			"items_grabbed": int(prop.num_of_items_currently_grabbed) if prop else 0,
			"is_holding_shotgun": bool(prop.is_holding_shotgun) if prop else false,
			"is_viewing_jammer": bool(prop.is_viewing_jammer) if prop else false,
			"is_stealing_item": bool(prop.is_stealing_item) if prop else false,
			"is_interacting_with_item": bool(prop.is_interacting_with_item) if prop else false,
			"invalid_item_ids": _get_invalid_item_ids(prop),
			"inventory": inv,
		}
		all_p.append(pdata)
		by_socket[p["socket"]] = pdata

	for p in players:
		if int(p["peer_id"]) > 0:
			server.send_json(int(p["peer_id"]), {
				"type": "state",
				"session_id": session_id,
				"lang": current_lang(),
				"joined": true,
				"in_match": true,
				"current_turn_socket": cur_turn_socket,
				"items_to_grab": items_to_grab,
				"me": by_socket.get(p["socket"], null),
				"players": all_p,
			})
