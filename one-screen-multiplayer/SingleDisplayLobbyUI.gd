extends CanvasLayer
class_name SingleDisplayLobbyUI

signal toggle_camera_requested()
signal skip_turn_requested()
signal restart_match_requested()
signal return_to_lobby_requested()
signal ip_changed(new_url: String)

var _root_panel : ColorRect
var _title_label : Label
var _hide_btn : Button
var _qr_rect : TextureRect
var _url_label : Label
var _next_ip_btn : Button
var _refresh_ip_btn : Button
var _ip_info_label : Label
var _players_hdr : Label
var _players_box : VBoxContainer
var _status_label : Label
var _match_actions_box : VBoxContainer
var _cam_btn : Button
var _skip_turn_btn : Button
var _restart_btn : Button
var _abort_btn : Button

var _hud_top_label : Label

var qr_script = null
var server_script = null
var i18n_script = null

var _ips : Array[String] = []
var _ip_idx := 0
var _in_match := false
var _is_overview := false
var _notice_text := ""
var _notice_until_msec := 0
var _last_players : Array = []
var _last_turn_socket := -1

func _t(key: String) -> String:
	if i18n_script:
		return i18n_script.t(key)
	return key

func _ready() -> void:
	layer = 120
	_ips = server_script.get_candidate_ips() if server_script else ["127.0.0.1"]
	_build_ui()
	apply_locale()
	_refresh_ip_display()
	refresh_players([])
	_root_panel.visible = false

func _build_ui() -> void:
	_hud_top_label = Label.new()
	_hud_top_label.visible = false
	_hud_top_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_hud_top_label.offset_top = 8
	_hud_top_label.offset_bottom = 30
	_hud_top_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_top_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_top_label.add_theme_font_size_override("font_size", 13)
	_hud_top_label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.88, 0.86))
	_hud_top_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.82))
	_hud_top_label.add_theme_constant_override("shadow_offset_x", 1)
	_hud_top_label.add_theme_constant_override("shadow_offset_y", 1)
	add_child(_hud_top_label)

	_root_panel = ColorRect.new()
	_root_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_panel.color = Color(0.02, 0.03, 0.02, 0.88)
	_root_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root_panel)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_panel.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(720, 420)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.03, 0.04, 0.03, 0.98)
	card_style.border_color = Color(0.24, 0.72, 0.34, 1.0)
	card_style.set_border_width_all(1)
	card_style.set_content_margin_all(20)
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)

	_title_label = Label.new()
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.add_theme_font_size_override("font_size", 18)
	_title_label.add_theme_color_override("font_color", Color(0.32, 0.96, 0.44))
	header.add_child(_title_label)

	_hide_btn = Button.new()
	_hide_btn.pressed.connect(func(): toggle_overlay(false))
	header.add_child(_hide_btn)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	vbox.add_child(body)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(250, 0)
	left.add_theme_constant_override("separation", 8)
	body.add_child(left)

	var qr_frame := PanelContainer.new()
	var qr_style := StyleBoxFlat.new()
	qr_style.bg_color = Color(0.84, 1.0, 0.88)
	qr_style.border_color = Color(0.24, 0.72, 0.34)
	qr_style.set_border_width_all(2)
	qr_style.set_content_margin_all(6)
	qr_frame.add_theme_stylebox_override("panel", qr_style)
	qr_frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	left.add_child(qr_frame)

	_qr_rect = TextureRect.new()
	_qr_rect.custom_minimum_size = Vector2(200, 200)
	_qr_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_qr_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_qr_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	qr_frame.add_child(_qr_rect)

	_url_label = Label.new()
	_url_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_url_label.add_theme_font_size_override("font_size", 15)
	_url_label.add_theme_color_override("font_color", Color(0.38, 1.0, 0.50))
	left.add_child(_url_label)

	var ip_row := HBoxContainer.new()
	ip_row.alignment = BoxContainer.ALIGNMENT_CENTER
	ip_row.add_theme_constant_override("separation", 8)
	left.add_child(ip_row)

	_next_ip_btn = Button.new()
	_next_ip_btn.pressed.connect(cycle_ip)
	ip_row.add_child(_next_ip_btn)

	_refresh_ip_btn = Button.new()
	_refresh_ip_btn.pressed.connect(refresh_ips)
	ip_row.add_child(_refresh_ip_btn)

	_ip_info_label = Label.new()
	_ip_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ip_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_ip_info_label.add_theme_font_size_override("font_size", 11)
	_ip_info_label.add_theme_color_override("font_color", Color(0.55, 0.72, 0.58))
	left.add_child(_ip_info_label)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	body.add_child(right)

	_players_hdr = Label.new()
	_players_hdr.add_theme_font_size_override("font_size", 14)
	_players_hdr.add_theme_color_override("font_color", Color(0.75, 0.95, 0.78))
	right.add_child(_players_hdr)

	_players_box = VBoxContainer.new()
	_players_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_players_box.add_theme_constant_override("separation", 6)
	right.add_child(_players_box)

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color(0.65, 0.85, 0.68))
	right.add_child(_status_label)

	_match_actions_box = VBoxContainer.new()
	_match_actions_box.visible = false
	_match_actions_box.add_theme_constant_override("separation", 8)
	right.add_child(_match_actions_box)

	var top_actions := HBoxContainer.new()
	top_actions.add_theme_constant_override("separation", 8)
	_match_actions_box.add_child(top_actions)

	_cam_btn = Button.new()
	_cam_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cam_btn.custom_minimum_size = Vector2(0, 34)
	_cam_btn.pressed.connect(func(): toggle_camera_requested.emit())
	top_actions.add_child(_cam_btn)

	_skip_turn_btn = Button.new()
	_skip_turn_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skip_turn_btn.custom_minimum_size = Vector2(0, 34)
	_skip_turn_btn.pressed.connect(func(): skip_turn_requested.emit())
	top_actions.add_child(_skip_turn_btn)

	var bottom_actions := HBoxContainer.new()
	bottom_actions.add_theme_constant_override("separation", 8)
	_match_actions_box.add_child(bottom_actions)

	_restart_btn = Button.new()
	_restart_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_restart_btn.custom_minimum_size = Vector2(0, 36)
	_restart_btn.pressed.connect(func():
		toggle_overlay(false)
		restart_match_requested.emit()
	)
	bottom_actions.add_child(_restart_btn)

	_abort_btn = Button.new()
	_abort_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_abort_btn.custom_minimum_size = Vector2(0, 36)
	_abort_btn.pressed.connect(func():
		toggle_overlay(false)
		return_to_lobby_requested.emit()
	)
	bottom_actions.add_child(_abort_btn)

func apply_locale() -> void:
	if _title_label == null:
		return
	_title_label.text = _t("overlay_title_match") if _in_match else _t("overlay_title_lobby")
	_hide_btn.text = _t("btn_close")
	_next_ip_btn.text = _t("btn_switch_ip")
	_refresh_ip_btn.text = _t("btn_refresh")
	_players_hdr.text = _t("players_header")
	_cam_btn.text = _t("cam_overview") if _is_overview else _t("cam_fp")
	_skip_turn_btn.text = _t("btn_skip_turn")
	_restart_btn.text = _t("btn_restart")
	_abort_btn.text = _t("btn_exit_lobby")
	_ip_info_label.text = _t("ip_hint") % get_ip_index_info()
	refresh_players(_last_players, _last_turn_socket)

func cycle_ip() -> void:
	if _ips.is_empty():
		return
	_ip_idx = (_ip_idx + 1) % _ips.size()
	_refresh_ip_display()

func refresh_ips() -> void:
	_ips = server_script.get_candidate_ips() if server_script else ["127.0.0.1"]
	_ip_idx = 0
	_refresh_ip_display()

func get_current_url() -> String:
	var ip := _ips[_ip_idx] if not _ips.is_empty() else "127.0.0.1"
	var port : int = server_script.HTTP_PORT if server_script else 8080
	return "http://%s:%d" % [ip, port]

func get_ip_index_info() -> String:
	return "%d/%d" % [_ip_idx + 1, max(1, _ips.size())]

func _refresh_ip_display() -> void:
	var url := get_current_url()
	_url_label.text = url
	if qr_script:
		_qr_rect.texture = qr_script.generate_texture(url, 8, 2, Color(0.01, 0.04, 0.02), Color(0.84, 1.0, 0.88))
	_ip_info_label.text = _t("ip_hint") % get_ip_index_info()
	ip_changed.emit(url)

func set_camera_overview(is_overview: bool) -> void:
	_is_overview = is_overview
	if _cam_btn:
		_cam_btn.text = _t("cam_overview") if is_overview else _t("cam_fp")

func set_status_notice(txt: String) -> void:
	_notice_text = txt
	_notice_until_msec = Time.get_ticks_msec() + 3500
	if _status_label:
		_status_label.text = txt
		_status_label.add_theme_color_override("font_color", Color(0.95, 0.78, 0.30))

func refresh_players(players: Array, current_turn_socket: int = -1) -> void:
	_last_players = players
	_last_turn_socket = current_turn_socket
	for c in _players_box.get_children():
		c.queue_free()

	for slot_idx in 4:
		var panel := PanelContainer.new()
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.05, 0.07, 0.05, 1.0)
		st.border_color = Color(0.18, 0.35, 0.22, 1.0)
		st.set_border_width_all(1)
		st.set_content_margin_all(8)
		panel.add_theme_stylebox_override("panel", st)
		_players_box.add_child(panel)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		panel.add_child(row)

		if slot_idx < players.size():
			var p : Dictionary = players[slot_idx]
			var is_turn : bool = _in_match and current_turn_socket != -1 and int(p.get("socket", -1)) == current_turn_socket
			if is_turn:
				st.border_color = Color(0.32, 0.96, 0.44, 1.0)

			var lbl := Label.new()
			var name_txt := "#%d  %s" % [slot_idx + 1, str(p.get("name", _t("default_player")))]
			if is_turn:
				name_txt += _t("turn_tag")
			lbl.text = name_txt
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.add_theme_font_size_override("font_size", 14)
			lbl.add_theme_color_override("font_color", Color(0.88, 1.0, 0.90))
			row.add_child(lbl)

			var conn_lbl := Label.new()
			var online : bool = int(p.get("peer_id", -1)) > 0
			conn_lbl.text = _t("online") if online else _t("offline")
			conn_lbl.add_theme_font_size_override("font_size", 12)
			conn_lbl.add_theme_color_override("font_color", Color(0.32, 1.0, 0.45) if online else Color(0.95, 0.45, 0.32))
			row.add_child(conn_lbl)
		else:
			var empty_lbl := Label.new()
			empty_lbl.text = _t("slot_empty") % [slot_idx + 1]
			empty_lbl.add_theme_font_size_override("font_size", 13)
			empty_lbl.add_theme_color_override("font_color", Color(0.35, 0.45, 0.37))
			row.add_child(empty_lbl)

	if Time.get_ticks_msec() < _notice_until_msec and _notice_text != "":
		_status_label.text = _notice_text
		_status_label.add_theme_color_override("font_color", Color(0.95, 0.78, 0.30))
	else:
		_notice_text = ""
		_status_label.add_theme_color_override("font_color", Color(0.65, 0.85, 0.68))
		if _in_match:
			_status_label.text = _t("status_in_match")
		else:
			_status_label.text = _t("status_lobby")

func set_in_match(in_match: bool) -> void:
	_in_match = in_match
	_hud_top_label.visible = in_match
	_match_actions_box.visible = in_match
	_title_label.text = _t("overlay_title_match") if in_match else _t("overlay_title_lobby")
	_root_panel.visible = false

func set_hud_text(txt: String) -> void:
	if _hud_top_label:
		_hud_top_label.text = txt

func toggle_overlay(force_state = null) -> void:
	if force_state == null:
		_root_panel.visible = not _root_panel.visible
	else:
		_root_panel.visible = bool(force_state)
	if _root_panel.visible:
		_notice_text = ""
		_notice_until_msec = 0
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func is_overlay_visible() -> bool:
	return _root_panel.visible
