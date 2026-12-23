extends Node
class_name SingleDisplayServer

signal client_connected(peer_id: int)
signal client_disconnected(peer_id: int)
signal message_received(peer_id: int, data: Dictionary)

const HTTP_PORT := 8080
const WS_PORT := 8081

var _http_server := TCPServer.new()
var _ws_server := TCPServer.new()
var _http_clients : Array[Dictionary] = []
var _ws_peers : Dictionary = {}
var _ws_open : Dictionary = {}
var _next_peer_id := 1
var _html_cache : PackedByteArray = PackedByteArray()
var _html_path := ""
var _web_dir := ""
var is_running := false

func start_servers(html_file_path: String) -> bool:
	_html_path = html_file_path
	_web_dir = html_file_path.get_base_dir()
	_reload_html()
	var err_http := _http_server.listen(HTTP_PORT, "0.0.0.0")
	var err_ws := _ws_server.listen(WS_PORT, "0.0.0.0")
	if err_http != OK or err_ws != OK:
		push_error("[PhoneMP] Failed to bind ports HTTP(%d)=%d WS(%d)=%d" % [HTTP_PORT, err_http, WS_PORT, err_ws])
		return false
	is_running = true
	print("[PhoneMP] HTTP listening on 0.0.0.0:%d, WS listening on 0.0.0.0:%d" % [HTTP_PORT, WS_PORT])
	return true

func stop_servers() -> void:
	is_running = false
	for pid in _ws_peers.keys():
		var ws : WebSocketPeer = _ws_peers[pid]
		ws.close()
	_ws_peers.clear()
	_ws_open.clear()
	_http_clients.clear()
	_http_server.stop()
	_ws_server.stop()

func _reload_html() -> void:
	if FileAccess.file_exists(_html_path):
		var f := FileAccess.open(_html_path, FileAccess.READ)
		if f:
			_html_cache = f.get_buffer(f.get_length())
			f.close()
			return
	_html_cache = "<html><body style='background:#000;color:#fff;font-family:monospace'>index.html not found</body></html>".to_utf8_buffer()

func _process(delta: float) -> void:
	if not is_running:
		return
	_poll_http(delta)
	_poll_ws()

func _poll_http(delta: float) -> void:
	while _http_server.is_connection_available():
		var tcp := _http_server.take_connection()
		if tcp:
			tcp.set_no_delay(true)
			_http_clients.append({
				"peer": tcp,
				"buf": "",
				"out": PackedByteArray(),
				"out_pos": 0,
				"sending": false,
				"t": 0.0,
			})

	var i := _http_clients.size() - 1
	while i >= 0:
		var item : Dictionary = _http_clients[i]
		var tcp : StreamPeerTCP = item["peer"]
		item["t"] += delta
		tcp.poll()
		var st := tcp.get_status()
		if st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE or item["t"] > 10.0:
			tcp.disconnect_from_host()
			_http_clients.remove_at(i)
			i -= 1
			continue
		if st == StreamPeerTCP.STATUS_CONNECTED:
			if not item["sending"]:
				var avail := tcp.get_available_bytes()
				if avail > 0:
					var chunk := tcp.get_utf8_string(avail)
					item["buf"] += chunk
					if item["buf"].find("\r\n\r\n") != -1 or item["buf"].find("\n\n") != -1:
						item["out"] = _build_http_response(item["buf"])
						item["out_pos"] = 0
						item["sending"] = true
			if item["sending"]:
				var out_buf : PackedByteArray = item["out"]
				var pos : int = item["out_pos"]
				if pos < out_buf.size():
					var res : Array = tcp.put_partial_data(out_buf.slice(pos))
					if int(res[0]) == OK:
						pos += int(res[1])
						item["out_pos"] = pos
					else:
						tcp.disconnect_from_host()
						_http_clients.remove_at(i)
						i -= 1
						continue
				if pos >= out_buf.size():
					tcp.disconnect_from_host()
					_http_clients.remove_at(i)
		i -= 1

func _build_http_response(raw_req: String) -> PackedByteArray:
	var first_line := raw_req.split("\n")[0].strip_edges()
	var parts := first_line.split(" ")
	var req_path := parts[1] if parts.size() >= 2 else "/"
	if req_path.find("?") != -1:
		req_path = req_path.split("?")[0]
	if req_path.begins_with("/favicon"):
		return "HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n".to_utf8_buffer()
	if req_path.begins_with("/fonts/"):
		var ffname := req_path.get_file()
		var ffpath := _web_dir + "/fonts/" + ffname
		if ffname.is_valid_filename() and FileAccess.file_exists(ffpath):
			var fa_f := FileAccess.open(ffpath, FileAccess.READ)
			if fa_f:
				var fbytes := fa_f.get_buffer(fa_f.get_length())
				fa_f.close()
				var ext := ffname.get_extension().to_lower()
				var ctype := "application/octet-stream"
				if ext == "ttf":
					ctype = "font/ttf"
				elif ext == "woff2":
					ctype = "font/woff2"
				elif ext == "woff":
					ctype = "font/woff"
				elif ext == "otf":
					ctype = "font/otf"
				var fhdr := (
					"HTTP/1.1 200 OK\r\n"
					+ "Content-Type: %s\r\n" % ctype
					+ "Content-Length: %d\r\n" % fbytes.size()
					+ "Cache-Control: public, max-age=86400\r\n"
					+ "Connection: close\r\n\r\n"
				).to_utf8_buffer()
				fhdr.append_array(fbytes)
				return fhdr
		return "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".to_utf8_buffer()

	if req_path.begins_with("/icons/") and req_path.ends_with(".png"):
		var fname := req_path.get_file()
		var fpath := _web_dir + "/icons/" + fname
		if fname.is_valid_filename() and FileAccess.file_exists(fpath):
			var fa := FileAccess.open(fpath, FileAccess.READ)
			if fa:
				var png_bytes := fa.get_buffer(fa.get_length())
				fa.close()
				var png_hdr := (
					"HTTP/1.1 200 OK\r\n"
					+ "Content-Type: image/png\r\n"
					+ "Content-Length: %d\r\n" % png_bytes.size()
					+ "Cache-Control: public, max-age=3600\r\n"
					+ "Connection: close\r\n\r\n"
				).to_utf8_buffer()
				png_hdr.append_array(png_bytes)
				return png_hdr
		return "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".to_utf8_buffer()

	_reload_html()
	var header := (
		"HTTP/1.1 200 OK\r\n"
		+ "Content-Type: text/html; charset=utf-8\r\n"
		+ "Content-Length: %d\r\n" % _html_cache.size()
		+ "Cache-Control: no-store, no-cache, must-revalidate\r\n"
		+ "Connection: close\r\n\r\n"
	).to_utf8_buffer()
	header.append_array(_html_cache)
	return header

func _poll_ws() -> void:
	while _ws_server.is_connection_available():
		var tcp := _ws_server.take_connection()
		if tcp:
			tcp.set_no_delay(true)
			var ws := WebSocketPeer.new()
			var err := ws.accept_stream(tcp)
			if err == OK:
				var pid := _next_peer_id
				_next_peer_id += 1
				_ws_peers[pid] = ws
				_ws_open[pid] = false

	var to_remove : Array[int] = []
	for pid in _ws_peers.keys():
		var ws : WebSocketPeer = _ws_peers[pid]
		ws.poll()
		var state := ws.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			if not _ws_open.get(pid, false):
				_ws_open[pid] = true
				client_connected.emit(pid)
			while ws.get_available_packet_count() > 0:
				var raw := ws.get_packet().get_string_from_utf8()
				var parsed = JSON.parse_string(raw)
				if typeof(parsed) == TYPE_DICTIONARY:
					message_received.emit(pid, parsed)
		elif state == WebSocketPeer.STATE_CLOSED:
			to_remove.append(pid)

	for pid in to_remove:
		var was_open : bool = _ws_open.get(pid, false)
		_ws_peers.erase(pid)
		_ws_open.erase(pid)
		if was_open:
			client_disconnected.emit(pid)

func send_json(peer_id: int, data: Dictionary) -> void:
	if not _ws_peers.has(peer_id):
		return
	var ws : WebSocketPeer = _ws_peers[peer_id]
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(data))

func broadcast_json(data: Dictionary) -> void:
	var txt := JSON.stringify(data)
	for pid in _ws_peers.keys():
		var ws : WebSocketPeer = _ws_peers[pid]
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			ws.send_text(txt)

func close_peer(peer_id: int) -> void:
	if _ws_peers.has(peer_id):
		var ws : WebSocketPeer = _ws_peers[peer_id]
		ws.close()
		_ws_peers.erase(peer_id)
		_ws_open.erase(peer_id)

static func get_candidate_ips() -> Array[String]:
	var scored : Array[Dictionary] = []
	var seen : Dictionary = {}
	for addr in IP.get_local_addresses():
		if addr.find(":") != -1:
			continue
		if addr.begins_with("127.") or addr.begins_with("169.254.") or addr == "0.0.0.0":
			continue
		if seen.has(addr):
			continue
		seen[addr] = true
		var score := 50
		if addr.begins_with("192.168."):
			score = 100
			if addr.begins_with("192.168.56."):
				score = 20
		elif addr.begins_with("172.20.10."):
			score = 105
		elif addr.begins_with("10."):
			score = 60
			if addr.begins_with("10.8.") or addr.begins_with("10.9."):
				score = 15
		elif addr.begins_with("172."):
			score = 30
		scored.append({"ip": addr, "score": score})
	scored.sort_custom(func(a, b): return a["score"] > b["score"])
	var out : Array[String] = []
	for item in scored:
		out.append(item["ip"])
	if out.is_empty():
		out.append("127.0.0.1")
	return out
