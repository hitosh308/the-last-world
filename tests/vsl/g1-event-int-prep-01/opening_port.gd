extends "res://src/game/vsl/presentation_port.gd"
## Keep the existing surface claim, token matching, release and result notification.

const OpeningSurface := preload("res://tests/vsl/g1-event-int-prep-01/opening_surface.gd")
const PROTECTED_CGS := ["astera_cg01_opening_r1", "astera_cg02_wind_r1"]


func play(step: Dictionary, run_token: String, step_index: int) -> void:
	var starts_here := _token.is_empty()
	super(step, run_token, step_index)
	if not starts_here or _token != run_token or _kind != "show_cg" or step.get("asset_id") not in PROTECTED_CGS:
		return
	var surface := _view() as OpeningSurface
	if surface != null:
		surface.protect_cg(step["asset_id"])
