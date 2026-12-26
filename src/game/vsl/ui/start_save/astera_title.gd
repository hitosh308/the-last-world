extends RefCounted
## Independent title resources from the Astera intake.

const BACKGROUND := "res://assets/vsl/astera/title/title_background.png"
const LOGO := "res://assets/vsl/astera/title/title_logo.png"
# Alpha bounds of the approved T3 PNG. Reuse them without reading the texture back at startup.
const LOGO_VISIBLE := Rect2(0, 0, 1740, 733)


static func open(flow: Control, settings := Callable(), quit := Callable()) -> bool:
	# A staged project's Web observer can load Launch before the editor imports PNGs.
	var background := load(BACKGROUND) as Texture2D
	var logo := load(LOGO) as Texture2D
	if background == null or logo == null:
		return false
	var wordmark := AtlasTexture.new()
	wordmark.atlas = logo
	wordmark.region = LOGO_VISIBLE
	wordmark.filter_clip = true
	return flow.open_title(background, settings, quit, wordmark)
