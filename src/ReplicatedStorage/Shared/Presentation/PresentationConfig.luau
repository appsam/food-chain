--!strict

local Palette = table.freeze({
	nearBlack = Color3.fromRGB(13, 18, 24),
	stone = Color3.fromRGB(58, 68, 78),
	stoneBright = Color3.fromRGB(112, 126, 138),
	text = Color3.fromRGB(246, 249, 252),
	cyan = Color3.fromRGB(62, 201, 224),
	green = Color3.fromRGB(83, 205, 139),
	amber = Color3.fromRGB(245, 188, 66),
	coral = Color3.fromRGB(239, 100, 107),
})

local Geometry = table.freeze({
	identityBase = Vector3.new(48, 4, 32),
	identityStem = Vector3.new(12, 44, 12),
	identityBlade = Vector3.new(8, 30, 18),
	identityOffset = Vector3.new(0, 2.25, 0),
	identityBladeSpacing = 14,
	identityBladeYaw = 18,
	identityBladeTilt = 8,
	labelOffset = Vector3.new(0, 34, 0),
	labelSize = UDim2.fromOffset(320, 76),
	labelTextSize = 28,
	labelMaxDistance = 520,
	labelStudsOffset = Vector3.new(0, 8, 0),
	silhouetteBase = Vector3.new(30, 3, 24),
	silhouetteOrigin = Vector3.new(0, 1, 320),
	silhouetteSpacing = 42,
	telegraphTrap = Vector3.new(30, 0.5, 30),
	telegraphBoundary = Vector3.new(42, 14, 5),
	telegraphRailThickness = 2,
	altarRib = Vector3.new(8, 38, 8),
	altarCrown = Vector3.new(54, 6, 10),
	altarFace = Vector3.new(22, 16, 4),
	altarRibRadius = 30,
	trapWitnessPosition = Vector3.new(0, 0.12, 62),
	arenaWitnessPosition = Vector3.new(680, 7, -119),
})

local Silhouettes = table.freeze({
	table.freeze({
		kind = "IngredientSilhouette",
		Label = "RAW INGREDIENT",
		color = Palette.cyan,
		body = Vector3.new(16, 16, 16),
		top = Vector3.new(5, 10, 5),
		bodyShape = Enum.PartType.Ball,
		topYaw = 0,
	}),
	table.freeze({
		kind = "RecipeSilhouette",
		Label = "CRAFTED RECIPE",
		color = Palette.green,
		body = Vector3.new(22, 14, 8),
		top = Vector3.new(26, 4, 12),
		bodyShape = Enum.PartType.Block,
		topYaw = 8,
	}),
	table.freeze({
		kind = "GadgetSilhouette",
		Label = "UTILITY GADGET",
		color = Palette.amber,
		body = Vector3.new(9, 22, 9),
		top = Vector3.new(22, 7, 7),
		bodyShape = Enum.PartType.Cylinder,
		topYaw = 90,
	}),
})

local Sectors = table.freeze({
	table.freeze({
		Index = 1,
		Code = "TIDE_SHELF",
		Id = "NORTH",
		Label = "TIDE SHELF",
		Color = Palette.cyan,
		Center = Vector3.new(0, 0, -150),
		Rotation = 0,
	}),
	table.freeze({
		Index = 2,
		Code = "SUN_QUARRY",
		Id = "EAST",
		Label = "SUN QUARRY",
		Color = Palette.amber,
		Center = Vector3.new(150, 0, 0),
		Rotation = 90,
	}),
	table.freeze({
		Index = 3,
		Code = "MOSS_BASIN",
		Id = "SOUTH",
		Label = "MOSS BASIN",
		Color = Palette.green,
		Center = Vector3.new(0, 0, 150),
		Rotation = 180,
	}),
	table.freeze({
		Index = 4,
		Code = "EMBER_RUINS",
		Id = "WEST",
		Label = "EMBER RUINS",
		Color = Palette.coral,
		Center = Vector3.new(-150, 0, 0),
		Rotation = 270,
	}),
})

local Telegraphs = table.freeze({
	TrapWarning = table.freeze({
		footprint = 30,
		timingScale = 1,
		color = Palette.amber,
		label = "TRAP",
		WarningLabel = "TRAP — KEEP CLEAR",
	}),
	ArenaBoundary = table.freeze({
		footprint = 42,
		timingScale = 1,
		color = Palette.coral,
		label = "BOUNDARY",
		WarningLabel = "ARENA EDGE — MOVES INWARD",
	}),
	HitFeedback = table.freeze({ color = Palette.coral, duration = 0.12 }),
	ScoreFeedback = table.freeze({ color = Palette.green, duration = 0.2 }),
	CraftFeedback = table.freeze({ color = Palette.cyan, duration = 0.2 }),
	PickupFeedback = table.freeze({ color = Palette.amber, duration = 0.12 }),
})

local Quality = table.freeze({
	mobileMaximumWidth = 932,
	DesktopHigh = table.freeze({ decorativeDensity = 3, particles = 20, mandatoryWarnings = true }),
	MobileLow = table.freeze({ decorativeDensity = 1, particles = 0, mandatoryWarnings = true }),
	ColorAssist = table.freeze({ semanticLabels = true, mandatoryWarnings = true }),
	ReducedMotion = table.freeze({ transitionSeconds = 0, mandatoryWarnings = true }),
})

local ArenaTelegraph = table.freeze({
	center = Vector3.new(680, 0.12, 0),
	segmentCount = 48,
	segmentSize = Vector3.new(18, 0.35, 4),
	phaseDuration = 180,
	shrinkStart = 60,
	shrinkEnd = 150,
	startRadius = 120,
	endRadius = 66,
	activeTransparency = 0.18,
	updateInterval = 0.1,
})

local Lighting = table.freeze({
	Lobby = table.freeze({
		brightness = 2.4,
		clockTime = 9.5,
		ambient = Color3.fromRGB(138, 148, 158),
		outdoor = Color3.fromRGB(170, 182, 190),
	}),
	Phase1 = table.freeze({
		brightness = 2.7,
		clockTime = 12,
		ambient = Color3.fromRGB(150, 162, 170),
		outdoor = Color3.fromRGB(190, 200, 206),
	}),
	Phase2 = table.freeze({
		brightness = 2.5,
		clockTime = 15.5,
		ambient = Color3.fromRGB(142, 150, 164),
		outdoor = Color3.fromRGB(180, 186, 198),
	}),
	Results = table.freeze({
		brightness = 2.6,
		clockTime = 10.5,
		ambient = Color3.fromRGB(150, 162, 156),
		outdoor = Color3.fromRGB(186, 198, 190),
	}),
})

return table.freeze({
	Version = "food-chain-presentation-v1",
	Palette = Palette,
	Geometry = Geometry,
	Silhouettes = Silhouettes,
	Sectors = Sectors,
	Telegraphs = Telegraphs,
	Quality = Quality,
	ArenaTelegraph = ArenaTelegraph,
	Lighting = Lighting,
	LightingEnvironment = table.freeze({ diffuseScale = 0.65, specularScale = 0.35 }),
	Feedback = table.freeze({
		fillTransparency = 1,
		outlineTransparency = 0,
		detailHiddenTransparency = 1,
		boundaryActiveTransparency = 0.08,
		boundaryInactiveTransparency = 0.55,
		telegraphSurfaceTransparency = 1,
		telegraphLineThickness = 0.05,
		labelBackgroundTransparency = 0.12,
		labelStrokeTransparency = 0,
	}),
	Haptics = table.freeze({ strength = 0.35, duration = 0.08 }),
	Audio = table.freeze({
		Pickup = table.freeze({
			assetId = "",
			playback = "local-safe-haptic",
			manifestPath = "assets/audio-cues.json#pickup",
			rollOffMin = 7,
			rollOffMax = 55,
			volume = 0.5,
		}),
		CraftComplete = table.freeze({
			assetId = "",
			playback = "local-safe-haptic",
			manifestPath = "assets/audio-cues.json#craft-complete",
			rollOffMin = 8,
			rollOffMax = 70,
			volume = 0.6,
		}),
		TrapArmed = table.freeze({
			assetId = "",
			playback = "local-safe-haptic",
			manifestPath = "assets/audio-cues.json#trap-armed",
			rollOffMin = 10,
			rollOffMax = 90,
			volume = 0.7,
		}),
		HitConfirmed = table.freeze({
			assetId = "",
			playback = "local-safe-haptic",
			manifestPath = "assets/audio-cues.json#hit-confirmed",
			rollOffMin = 6,
			rollOffMax = 45,
			volume = 0.45,
		}),
		ScoreAwarded = table.freeze({
			assetId = "",
			playback = "local-safe-haptic",
			manifestPath = "assets/audio-cues.json#score-awarded",
			rollOffMin = 8,
			rollOffMax = 65,
			volume = 0.55,
		}),
	}),
	Launch = table.freeze({
		icon = "assets/launch-art.json#icon",
		thumbnail = "assets/launch-art.json#thumbnail",
		keyArt = "assets/launch-art.json#key-art",
	}),
})
