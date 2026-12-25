extends RefCounted
## Independent title resources from the Astera intake.

const BACKGROUND := preload("res://assets/vsl/astera/title/title_background.png")
const LOGO := preload("res://assets/vsl/astera/title/title_logo.png")

static func open(flow: Control, settings := Callable(), quit := Callable()) -> bool:
	return flow.open_title(BACKGROUND, settings, quit, LOGO)
