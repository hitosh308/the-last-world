extends RefCounted
## Independent title resources from the Astera intake.

const BACKGROUND := "res://assets/vsl/astera/title/title_background.png"
const LOGO := "res://assets/vsl/astera/title/title_logo.png"


static func open(flow: Control, settings := Callable(), quit := Callable()) -> bool:
	# A staged project's Web observer can load Launch before the editor imports PNGs.
	var background := load(BACKGROUND) as Texture2D
	var logo := load(LOGO) as Texture2D
	return background != null and logo != null and flow.open_title(background, settings, quit, logo)
