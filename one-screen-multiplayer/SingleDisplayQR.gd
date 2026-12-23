extends RefCounted
class_name SingleDisplayQR

const GF_EXP_SIZE = 512

static var _gf_exp : PackedInt32Array
static var _gf_log : PackedInt32Array
static var _gf_ready := false

const VERSIONS = [
	[1, 21, 26, 7, 19, -1],
	[2, 25, 44, 10, 34, 18],
	[3, 29, 70, 15, 55, 22],
	[4, 33, 100, 20, 80, 26],
]

static func _init_gf() -> void:
	if _gf_ready:
		return
	_gf_exp.resize(GF_EXP_SIZE)
	_gf_log.resize(256)
	var x := 1
	for i in 255:
		_gf_exp[i] = x
		_gf_log[x] = i
		x <<= 1
		if x & 0x100:
			x ^= 0x11D
	for i in range(255, GF_EXP_SIZE):
		_gf_exp[i] = _gf_exp[i - 255]
	_gf_ready = true

static func _gf_mul(a: int, b: int) -> int:
	if a == 0 or b == 0:
		return 0
	return _gf_exp[_gf_log[a] + _gf_log[b]]

static func _rs_generator(degree: int) -> Array[int]:
	var g : Array[int] = [1]
	for i in degree:
		var next : Array[int] = []
		next.resize(g.size() + 1)
		next.fill(0)
		var factor = _gf_exp[i]
		for j in g.size():
			next[j] ^= g[j]
			next[j + 1] ^= _gf_mul(g[j], factor)
		g = next
	return g

static func _rs_encode(data: PackedByteArray, ec_len: int) -> PackedByteArray:
	_init_gf()
	var gen := _rs_generator(ec_len)
	var res := PackedByteArray()
	res.resize(ec_len)
	res.fill(0)
	for b in data:
		var factor : int = b ^ res[0]
		for i in ec_len - 1:
			res[i] = res[i + 1]
		res[ec_len - 1] = 0
		if factor != 0:
			for i in ec_len:
				res[i] ^= _gf_mul(gen[i + 1], factor)
	return res

static func generate_texture(text: String, scale: int = 8, quiet: int = 2, fg: Color = Color.BLACK, bg: Color = Color.WHITE) -> ImageTexture:
	var bytes := text.to_utf8_buffer()
	var ver_info = null
	for v in VERSIONS:
		if bytes.size() + 2 <= v[4]:
			ver_info = v
			break
	if ver_info == null:
		ver_info = VERSIONS[VERSIONS.size() - 1]
		bytes = bytes.slice(0, ver_info[4] - 2)

	var size : int = ver_info[1]
	var ec_len : int = ver_info[3]
	var data_cap : int = ver_info[4]
	var align_pos : int = ver_info[5]

	var bits : Array[int] = []
	_push_bits(bits, 0b0100, 4)
	_push_bits(bits, bytes.size(), 8)
	for b in bytes:
		_push_bits(bits, b, 8)
	var max_bits := data_cap * 8
	var term := mini(4, max_bits - bits.size())
	_push_bits(bits, 0, term)
	while bits.size() % 8 != 0:
		bits.append(0)

	var data_bytes := PackedByteArray()
	for i in range(0, bits.size(), 8):
		var v := 0
		for k in 8:
			v = (v << 1) | bits[i + k]
		data_bytes.append(v)

	var pad_toggle := 0
	while data_bytes.size() < data_cap:
		data_bytes.append(0xEC if (pad_toggle % 2 == 0) else 0x11)
		pad_toggle += 1

	var ec_bytes := _rs_encode(data_bytes, ec_len)
	var all_bytes := PackedByteArray()
	all_bytes.append_array(data_bytes)
	all_bytes.append_array(ec_bytes)

	var mat : Array = []
	var resv : Array = []
	for y in size:
		var row := PackedInt32Array()
		row.resize(size)
		row.fill(0)
		mat.append(row)
		var rrow := PackedInt32Array()
		rrow.resize(size)
		rrow.fill(0)
		resv.append(rrow)

	_place_finder(mat, resv, size, 0, 0)
	_place_finder(mat, resv, size, size - 7, 0)
	_place_finder(mat, resv, size, 0, size - 7)

	for i in range(8, size - 8):
		var bit := 1 if (i % 2 == 0) else 0
		mat[6][i] = bit
		resv[6][i] = 1
		mat[i][6] = bit
		resv[i][6] = 1

	if align_pos > 0:
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var ax := align_pos + dx
				var ay := align_pos + dy
				var on := (absi(dx) == 2 or absi(dy) == 2 or (dx == 0 and dy == 0))
				mat[ay][ax] = 1 if on else 0
				resv[ay][ax] = 1

	for i in 9:
		if i != 6:
			resv[8][i] = 1
			resv[i][8] = 1
	for i in 8:
		resv[8][size - 1 - i] = 1
		resv[size - 1 - i][8] = 1
	mat[size - 8][8] = 1
	resv[size - 8][8] = 1

	var all_bits : Array[int] = []
	for b in all_bytes:
		for k in range(7, -1, -1):
			all_bits.append((b >> k) & 1)

	var bit_idx := 0
	var x := size - 1
	var upward := true
	while x > 0:
		if x == 6:
			x -= 1
		for step in size:
			var y := (size - 1 - step) if upward else step
			for dx in [0, -1]:
				var cx : int = x + dx
				if resv[y][cx] == 0:
					var bit := all_bits[bit_idx] if bit_idx < all_bits.size() else 0
					bit_idx += 1
					if (y + cx) % 2 == 0:
						bit ^= 1
					mat[y][cx] = bit
		x -= 2
		upward = !upward

	var fmt := 0x77C4
	for i in 6:
		var b := (fmt >> (14 - i)) & 1
		mat[8][i] = b
		mat[size - 1 - i][8] = b
	mat[8][7] = (fmt >> 8) & 1
	mat[8][8] = (fmt >> 7) & 1
	mat[7][8] = (fmt >> 6) & 1
	mat[size - 7][8] = (fmt >> 8) & 1
	mat[8][size - 8] = (fmt >> 7) & 1
	mat[8][size - 7] = (fmt >> 6) & 1
	for i in 6:
		var b := (fmt >> (5 - i)) & 1
		mat[5 - i][8] = b
		mat[8][size - 6 + i] = b

	var img_size := (size + quiet * 2) * scale
	var img := Image.create(img_size, img_size, false, Image.FORMAT_RGB8)
	img.fill(bg)
	for y in size:
		for cx in size:
			if mat[y][cx] == 1:
				var px := (cx + quiet) * scale
				var py := (y + quiet) * scale
				img.fill_rect(Rect2i(px, py, scale, scale), fg)

	return ImageTexture.create_from_image(img)

static func _push_bits(bits: Array[int], val: int, count: int) -> void:
	for i in range(count - 1, -1, -1):
		bits.append((val >> i) & 1)

static func _place_finder(mat: Array, resv: Array, size: int, ox: int, oy: int) -> void:
	for dy in range(-1, 8):
		for dx in range(-1, 8):
			var x := ox + dx
			var y := oy + dy
			if x < 0 or y < 0 or x >= size or y >= size:
				continue
			resv[y][x] = 1
			if dx == -1 or dy == -1 or dx == 7 or dy == 7:
				mat[y][x] = 0
			elif dx == 0 or dy == 0 or dx == 6 or dy == 6:
				mat[y][x] = 1
			elif dx >= 2 and dx <= 4 and dy >= 2 and dy <= 4:
				mat[y][x] = 1
			else:
				mat[y][x] = 0
