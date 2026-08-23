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
	identityBase = Vector3.new(26, 3, 18),
	identityStem = Vector3.new(7, 30, 7),
	identityBlade = Vector3.new(4, 18, 12),
	identityOffset = Vector3.new(0, 1.75, 0),
	identityBladeSpacing = 8,
	identityBladeYaw = 18,
	identityBladeTilt = 8,
	labelOffset = Vector3.new(0, 22, 0),
	labelSize = UDim2.fromOffset(184, 48),
	labelTextSize = 16,
	labelMaxDistance = 220,
	labelStudsOffset = Vector3.new(0, 2, 0),
	silhouetteBase = Vector3.new(14, 2, 14),
	silhouetteOrigin = Vector3.new(0, 1, 320),
	silhouetteSpacing = 22,
	telegraphTrap = Vector3.new(10, 0.18, 10),
	telegraphBoundary = Vector3.new(12, 5, 2),
	altarRib = Vector3.new(4, 28, 4),
	altarCrown = Vector3.new(30, 3, 5),
	altarRibRadius = 20,
	trapWitnessPosition = Vector3.new(0, 0.12, 62),
	arenaWitnessPosition = Vector3.new(680, 2.5, -119),
})

local Silhouettes = table.freeze({
	table.freeze({
		kind = "IngredientSilhouette",
		color = Palette.cyan,
		body = Vector3.new(9, 9, 9),
		top = Vector3.new(3, 7, 3),
		bodyShape = Enum.PartType.Ball,
		topYaw = 0,
	}),
	table.freeze({
		kind = "RecipeSilhouette",
		color = Palette.green,
		body = Vector3.new(12, 8, 4),
		top = Vector3.new(14, 2, 7),
		bodyShape = Enum.PartType.Block,
		topYaw = 8,
	}),
	table.freeze({
		kind = "GadgetSilhouette",
		color = Palette.amber,
		body = Vector3.new(5, 13, 5),
		top = Vector3.new(13, 4, 4),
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
		footprint = 10,
		timingScale = 1,
		color = Palette.amber,
		label = "TRAP",
	}),
	ArenaBoundary = table.freeze({
		footprint = 12,
		timingScale = 1,
		color = Palette.coral,
		label = "BOUNDARY",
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
	segmentCount = 36,
	segmentSize = Vector3.new(10, 0.12, 1),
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
		labelBackgroundTransparency = 1,
		labelStrokeTransparency = 0,
	}),
	Haptics = table.freeze({ strength = 0.35, duration = 0.08 }),
	Audio = table.freeze({
		Pickup = table.freeze({ assetId = "", rollOffMin = 7, rollOffMax = 55, volume = 0.5 }),
		CraftComplete = table.freeze({
			assetId = "",
			rollOffMin = 8,
			rollOffMax = 70,
			volume = 0.6,
		}),
		TrapArmed = table.freeze({ assetId = "", rollOffMin = 10, rollOffMax = 90, volume = 0.7 }),
		HitConfirmed = table.freeze({
			assetId = "",
			rollOffMin = 6,
			rollOffMax = 45,
			volume = 0.45,
		}),
		ScoreAwarded = table.freeze({
			assetId = "",
			rollOffMin = 8,
			rollOffMax = 65,
			volume = 0.55,
		}),
	}),
	Launch = table.freeze({
		icon = "generated://StudioCapture/launch-icon",
		thumbnail = "generated://StudioCapture/launch-thumbnail",
		keyArt = "generated://StudioCapture/launch-key-art",
	}),
})
