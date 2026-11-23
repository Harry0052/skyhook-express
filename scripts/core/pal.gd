class_name Pal
extends RefCounted
## Skyhook Express colour tokens (from the blueprint) and the shades derived from them.

const NAVY := Color("14213D")
const CYAN := Color("4DD5FF")
const AMBER := Color("FFB45E")
const SNOW := Color("F7F8FC")
## Derived accent used only for danger and the top chain tier.
const CORAL := Color("FF6B6B")
const MINT := Color("6FE3A5")
const SURFACE := Color("1E2E55")
const SURFACE_ALT := Color("2C4072")
const OUTLINE := Color("3E5391")
const TEXT_DIM := Color("A9B6D6")


static func ui() -> Dictionary:
	return {
		"bg": NAVY, "surface": SURFACE, "surface_alt": SURFACE_ALT,
		"primary": CYAN, "on_primary": Color("0A1A33"),
		"accent": AMBER, "on_accent": Color("2A1700"),
		"text": SNOW, "text_dim": TEXT_DIM,
		"danger": CORAL, "success": MINT, "outline": OUTLINE,
	}


## Rope / chain colour: it deepens at 3, 5 and 10 perfect moves.
static func chain_color(tier: int) -> Color:
	match tier:
		1:
			return CYAN
		2:
			return AMBER
		3:
			return CORAL
	return SNOW


static func hex(value: Variant) -> Color:
	return Color(str(value))
