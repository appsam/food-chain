--!strict

local Colors = table.freeze({
	canvas = Color3.fromRGB(13, 18, 24),
	surface = Color3.fromRGB(26, 34, 43),
	surfaceRaised = Color3.fromRGB(35, 45, 56),
	surfaceQuiet = Color3.fromRGB(20, 27, 35),
	border = Color3.fromRGB(88, 103, 119),
	borderStrong = Color3.fromRGB(137, 153, 169),
	text = Color3.fromRGB(246, 249, 252),
	textMuted = Color3.fromRGB(185, 198, 211),
	textInverse = Color3.fromRGB(10, 15, 20),
	accent = Color3.fromRGB(62, 201, 224),
	accentStrong = Color3.fromRGB(24, 154, 184),
	success = Color3.fromRGB(83, 205, 139),
	warning = Color3.fromRGB(245, 188, 66),
	danger = Color3.fromRGB(239, 100, 107),
	focus = Color3.fromRGB(255, 226, 110),
	disabled = Color3.fromRGB(92, 104, 116),
	scrim = Color3.fromRGB(4, 7, 10),
})

local Spacing = table.freeze({
	none = 0,
	xxs = 4,
	xs = 8,
	sm = 12,
	md = 16,
	lg = 24,
	xl = 32,
})

local Radii = table.freeze({
	none = 0,
	small = 4,
	medium = 6,
	large = 8,
})

local Typography = table.freeze({
	caption = 12,
	label = 14,
	body = 16,
	title = 20,
	display = 28,
	lineHeightTight = 1.05,
	lineHeightBody = 1.25,
})

local Controls = table.freeze({
	touch = 48,
	icon = 20,
	action = 56,
	interact = 64,
	attack = 72,
	focusStroke = 2,
	borderStroke = 1,
})

local Z = table.freeze({
	background = 0,
	hud = 10,
	tooltip = 40,
	modalScrim = 90,
	modal = 100,
	toast = 200,
})

local Motion = table.freeze({
	immediate = 0,
	quick = 0.12,
	standard = 0.2,
	reduced = 0,
})

return table.freeze({
	Colors = Colors,
	Spacing = Spacing,
	Radii = Radii,
	Typography = Typography,
	Controls = Controls,
	Z = Z,
	Motion = Motion,
	TextScale = table.freeze({ min = 0.9, default = 1, max = 1.15 }),
	Contrast = table.freeze({ normalText = 4.5, largeText = 3, focus = 3 }),
	SafeArea = table.freeze({ edge = 24, compactEdge = 12, maximumInsetRatio = 0.25 }),
	Transparency = table.freeze({ surface = 0.08, quiet = 0.18, scrim = 0.32, disabled = 0.18 }),
})
