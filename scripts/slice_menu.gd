class_name SliceMenu
extends Node3D
## Floating menu you operate with the sabers: slice through a panel to pick it.
## show_menu(title, body, items) lays the panels out in a column within arm's reach; `chosen(index)` fires on a slice.

signal chosen(index: int)

const PANEL := Vector2(0.95, 0.15)
const GAP := 0.2
const TOP := 1.72
const DEPTH := -0.95
const ARM_DELAY := 0.6          # seconds before a fresh menu accepts slices

var _title: Label3D
var _body: Label3D
var _panels: Array[Dictionary] = []   # {node, mat, label}
var _font := FontVariation.new()
var _age := 0.0


func _ready() -> void:
	_font.base_font = ThemeDB.fallback_font
	_font.variation_embolden = 0.9
	_title = _label(self, 96, Vector3(0, 2.35, -1.6))
	_body = _label(self, 44, Vector3(0, 1.98, -1.6))
	_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_body.line_spacing = 6
	visible = false


func show_menu(title: String, body: String, items: Array) -> void:
	for p in _panels:
		p.node.queue_free()
	_panels.clear()
	_title.text = title
	_body.text = body
	var top := TOP - (0.35 if body != "" else 0.0)
	for i in items.size():
		var n := Node3D.new()
		n.position = Vector3(0, top - i * GAP, DEPTH)
		add_child(n)
		var q := QuadMesh.new()
		q.size = PANEL
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.35, 0.2, 0.6, 0.55)
		m.disable_fog = true
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = m
		n.add_child(mi)
		var l := _label(n, 48, Vector3(0, 0, 0.005))
		l.text = str(items[i])
		_panels.append({"node": n, "mat": m, "label": l})
	_age = 0.0
	visible = true


func hide_menu() -> void:
	visible = false


## Call every frame with each blade's [hilt, tip] and tip speed (m/s).
func handle(blades: Array, speeds: Array, min_speed: float, delta: float) -> void:
	if not visible:
		return
	_age += delta
	for i in _panels.size():
		var p: Dictionary = _panels[i]
		var touched := false
		for b in blades.size():
			if _crosses(p.node, blades[b]):
				touched = true
				if speeds[b] >= min_speed and _age >= ARM_DELAY:
					chosen.emit(i)
					return
		p.mat.albedo_color = Color(0.9, 0.5, 1.0, 0.8) if touched else Color(0.35, 0.2, 0.6, 0.55)


func _crosses(panel: Node3D, seg: Array) -> bool:
	var inv := panel.global_transform.affine_inverse()
	for k in 9:
		var p: Vector3 = inv * (seg[0] as Vector3).lerp(seg[1], k / 8.0)
		if absf(p.x) < PANEL.x / 2.0 and absf(p.y) < PANEL.y / 2.0 and absf(p.z) < 0.1:
			return true
	return false


func _label(parent: Node3D, size: int, pos: Vector3) -> Label3D:
	var l := Label3D.new()
	l.font = _font
	l.font_size = size
	l.pixel_size = 0.0022
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	parent.add_child(l)
	return l
