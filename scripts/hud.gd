class_name Hud
extends Node3D
## In-world HUD at the sides of the runway: combo on the left, score and multiplier on the right,
## energy bar under the runway, judgement pop-ups (cut score, "MISS") where the cube was, a red shake when
## the combo breaks, the countdown, and a red veil while the head is inside a wall.

const POPUPS := 8
const POPUP_LIFE := 0.6
const LEFT_PANEL := Vector3(-1.45, 1.05, -2.6)
const RIGHT_PANEL := Vector3(1.45, 1.05, -2.6)

var _font := FontVariation.new()
var _combo_title: Label3D
var _combo: Label3D
var _score: Label3D
var _mult: Label3D
var _accuracy: Label3D
var _bar_fill: MeshInstance3D
var _title: Label3D
var _panels: Array[Node3D] = []
var _energy_fill: MeshInstance3D
var _energy_mat: StandardMaterial3D
var _veil: MeshInstance3D
var _veil_mat: StandardMaterial3D
var _popups: Array[Label3D] = []
var _popup_age: Array[float] = []
var _next_popup := 0

var _shown_score := 0.0
var _target_score := 0
var _last_combo := -1
var _last_mult := -1
var _combo_punch := 0.0
var _break_t := 0.0
var _title_t := 3.0


func _ready() -> void:
	_font.base_font = ThemeDB.fallback_font
	_font.variation_embolden = 0.9
	_font.spacing_glyph = 2

	var left := _panel(LEFT_PANEL, deg_to_rad(18))
	_combo_title = _label(left, "COMBO", 40, Vector3(0, 0.32, 0))
	_combo = _label(left, "0", 120, Vector3.ZERO)

	var right := _panel(RIGHT_PANEL, deg_to_rad(-18))
	_score = _label(right, "0", 84, Vector3(0, 0.3, 0))
	_mult = _label(right, "×1", 72, Vector3(0, 0.02, 0))
	_accuracy = _label(right, "", 32, Vector3(0, -0.33, 0))
	_accuracy.modulate = Color(1, 1, 1, 0.6)
	var bg := _quad(right, Vector2(0.62, 0.05), Color(1, 1, 1, 0.12), Vector3(0, -0.18, 0))
	bg.sorting_offset = -0.01
	_bar_fill = _quad(right, Vector2(0.62, 0.05), Color(1.0, 0.85, 0.3, 0.9), Vector3(0, -0.18, 0.002))

	var energy := _panel(Vector3(0, 0.32, -2.3), 0.0)
	energy.rotation.x = deg_to_rad(-35)                  # tilted up toward the eyes
	_quad(energy, Vector2(1.2, 0.07), Color(1, 1, 1, 0.12), Vector3.ZERO).sorting_offset = -0.01
	_energy_fill = _quad(energy, Vector2(1.2, 0.07), Color.WHITE, Vector3(0, 0, 0.002))
	_energy_mat = _energy_fill.material_override
	_panels = [left, right, energy]

	_title = _label(self, "PICO SABER", 160, Vector3(0, 2.6, -4.0))
	_title.modulate = Color(1.0, 0.9, 1.0)
	_title.outline_modulate = Color(0.6, 0.1, 0.8)

	for i in POPUPS:
		var p := _label(self, "", 64, Vector3.ZERO)
		p.no_depth_test = true
		p.render_priority = 10
		p.outline_render_priority = 9
		p.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		p.visible = false
		_popups.append(p)
		_popup_age.append(POPUP_LIFE)


func set_state(score: int, combo: int, mult: int, fill: float, hits: int, total: int) -> void:
	_target_score = score
	if combo != _last_combo:
		if combo > _last_combo:
			_combo_punch = 1.0
		_last_combo = combo
		_combo.text = str(combo)
	if mult != _last_mult:
		_last_mult = mult
		_mult.text = "×%d" % mult
		_mult.modulate = [Color.WHITE, Color(0.6, 1, 0.6), Color(0.5, 0.85, 1), Color(1, 0.8, 0.3)][clampi(mult - 1, 0, 3)]
	_bar_fill.scale.x = maxf(fill, 0.001)
	_bar_fill.position.x = -0.31 * (1.0 - fill)
	var acc := "%d / %d" % [hits, total]
	if _accuracy.text != acc:
		_accuracy.text = acc


## Energy 0..1: the bar runs red→white→green.
func set_energy(e: float) -> void:
	_energy_fill.scale.x = maxf(e, 0.001)
	_energy_fill.position.x = -0.6 * (1.0 - e)
	_energy_mat.albedo_color = Color(1, 0.25, 0.25, 0.9).lerp(Color(0.9, 0.9, 1, 0.9), clampf(e * 2.0, 0, 1)).lerp(Color(0.4, 1, 0.6, 0.9), clampf(e * 2.0 - 1.0, 0, 1))


func show_panels(on: bool) -> void:
	for p in _panels:
		p.visible = on


## Red veil in front of the eyes while the head is inside a wall.
func attach_veil(camera: Camera3D) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(0.6, 0.4)
	_veil_mat = StandardMaterial3D.new()
	_veil_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_veil_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_veil_mat.no_depth_test = true
	_veil_mat.render_priority = 20
	_veil_mat.albedo_color = Color(1, 0.1, 0.15, 0.0)
	_veil = MeshInstance3D.new()
	_veil.mesh = q
	_veil.material_override = _veil_mat
	_veil.position = Vector3(0, 0, -0.1)
	_veil.visible = false
	camera.add_child(_veil)


func set_veil(amount: float) -> void:
	if _veil:
		_veil.visible = amount > 0.01
		_veil_mat.albedo_color.a = 0.35 * amount


func popup(text: String, color: Color, at: Vector3) -> void:
	var p := _popups[_next_popup]
	_popup_age[_next_popup] = 0.0
	_next_popup = (_next_popup + 1) % _popups.size()
	p.text = text
	p.modulate = color
	p.position = at
	p.visible = true


func combo_break() -> void:
	_break_t = 0.4


func show_title(text: String, seconds: float = 2.0) -> void:
	_title.text = text
	_title_t = seconds


func _process(delta: float) -> void:
	if int(_shown_score) != _target_score:
		_shown_score = move_toward(_shown_score, _target_score, maxf(absf(_target_score - _shown_score) * 12.0, 200.0) * delta)
		_score.text = str(int(_shown_score))

	_combo_punch = move_toward(_combo_punch, 0.0, delta * 6.0)
	_combo.scale = Vector3.ONE * (1.0 + 0.25 * _combo_punch)
	if _break_t > 0.0:
		_break_t -= delta
		_combo.modulate = Color(1, 0.2, 0.2)
		_combo_title.modulate = Color(1, 0.2, 0.2)
		_combo.position.x = sin(_break_t * 90.0) * 0.04 * (_break_t / 0.4)
	else:
		_combo.modulate = Color.WHITE
		_combo_title.modulate = Color(1, 1, 1, 0.7)
		_combo.position.x = 0.0

	if _title_t > 0.0:
		_title_t -= delta
		_title.modulate.a = clampf(_title_t, 0.0, 1.0)
		_title.visible = _title_t > 0.0

	for i in _popups.size():
		if _popup_age[i] >= POPUP_LIFE:
			continue
		_popup_age[i] += delta
		var k := _popup_age[i] / POPUP_LIFE
		var p := _popups[i]
		p.position.y += delta * 0.5
		p.scale = Vector3.ONE * (1.0 + 0.4 * exp(-k * 12.0))
		p.modulate.a = 1.0 - k * k
		p.outline_modulate.a = p.modulate.a
		p.visible = k < 1.0


func _panel(pos: Vector3, yaw: float) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw
	add_child(n)
	return n


func _label(parent: Node3D, text: String, size: int, pos: Vector3) -> Label3D:
	var l := Label3D.new()
	l.font = _font
	l.text = text
	l.font_size = size
	l.pixel_size = 0.0022
	l.outline_size = 14
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	l.double_sided = false
	parent.add_child(l)
	return l


func _quad(parent: Node3D, size: Vector2, color: Color, pos: Vector3) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = size
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.disable_fog = true
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi
