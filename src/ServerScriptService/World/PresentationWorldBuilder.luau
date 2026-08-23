--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Presentation.PresentationConfig)
local WorldParts = require(script.Parent.WorldParts)

local PresentationWorldBuilder = {}

local PIXEL_GLYPHS = table.freeze({
	A = { "010", "101", "111", "101", "101" },
	B = { "110", "101", "110", "101", "110" },
	C = { "011", "100", "100", "100", "011" },
	D = { "110", "101", "101", "101", "110" },
	E = { "111", "100", "110", "100", "111" },
	F = { "111", "100", "110", "100", "100" },
	G = { "011", "100", "101", "101", "011" },
	H = { "101", "101", "111", "101", "101" },
	I = { "111", "010", "010", "010", "111" },
	K = { "101", "101", "110", "101", "101" },
	L = { "100", "100", "100", "100", "111" },
	M = { "101", "111", "111", "101", "101" },
	N = { "101", "111", "111", "111", "101" },
	O = { "010", "101", "101", "101", "010" },
	P = { "110", "101", "110", "100", "100" },
	Q = { "010", "101", "101", "011", "001" },
	R = { "110", "101", "110", "101", "101" },
	S = { "011", "100", "010", "001", "110" },
	T = { "111", "010", "010", "010", "010" },
	U = { "101", "101", "101", "101", "111" },
	V = { "101", "101", "101", "101", "010" },
	W = { "101", "101", "111", "111", "101" },
	Y = { "101", "101", "010", "010", "010" },
})

local function presentationPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	stableId: string,
	spatialKind: string,
	tags: { string },
	attributes: { [string]: string | number | boolean }?
): Part
	local values = attributes or {}
	values.PresentationOnly = true
	values.BaseTransparency = 0
	return WorldParts.createPart(parent, {
		name = name,
		size = size,
		cframe = cframe,
		color = color,
		material = material,
		canCollide = false,
		canTouch = false,
		canQuery = false,
		castShadow = false,
		metadata = {
			stableId = stableId,
			spatialKind = spatialKind,
			tags = tags,
			attributes = values,
		},
	})
end

local function buildPhysicalText(
	parent: Instance,
	panel: BasePart,
	name: string,
	text: string,
	pixel: number,
	yOffset: number,
	color: Color3
)
	local normalized = string.gsub(string.upper(text), "—", " ")
	local advance = pixel * 4
	local totalWidth = math.max(pixel, #normalized * advance - pixel)
	for characterIndex = 1, #normalized do
		local glyph = PIXEL_GLYPHS[string.sub(normalized, characterIndex, characterIndex)]
		if glyph ~= nil then
			for rowIndex, row in ipairs(glyph) do
				for columnIndex = 1, 3 do
					if string.sub(row, columnIndex, columnIndex) == "1" then
						local block = Instance.new("Part")
						block.Name = `{name}Glyph`
						block.Anchored = true
						block.CanCollide = false
						block.CanTouch = false
						block.CanQuery = false
						block.CastShadow = false
						block.Material = Enum.Material.Neon
						block.Color = color
						block.Size = Vector3.new(pixel * 0.82, pixel * 0.82, panel.Size.Z + 0.32)
						local x = totalWidth / 2
							- (characterIndex - 1) * advance
							- (columnIndex - 1) * pixel
						local y = yOffset + (3 - rowIndex) * pixel
						block.CFrame = panel.CFrame * CFrame.new(x, y, 0)
						block:SetAttribute("PresentationOnly", true)
						block:SetAttribute("PhysicalGlyph", true)
						block.Parent = parent
					end
				end
			end
		end
	end
end

local function addLabel(
	anchor: BasePart,
	text: string,
	color: Color3,
	identity: string,
	colorAssistOnly: boolean
)
	local prominent = string.find(text, "\n", 1, true) ~= nil
	local billboard = Instance.new("BillboardGui")
	billboard.Name = if colorAssistOnly then "AssistLabel" else "IdentityLabel"
	billboard.Size = if prominent
		then Config.Geometry.identityLabelSize
		else Config.Geometry.labelSize
	billboard.StudsOffset = if colorAssistOnly
		then Config.Geometry.labelStudsOffset
		elseif prominent then Config.Geometry.identityLabelOffset
		else Config.Geometry.labelOffset
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = if prominent
		then Config.Geometry.identityLabelMaxDistance
		else Config.Geometry.labelMaxDistance
	billboard.Enabled = not colorAssistOnly
	billboard:SetAttribute("PresentationOnly", true)
	billboard:SetAttribute("Identity", identity)
	billboard:SetAttribute("ColorAssistOnly", colorAssistOnly)
	billboard.Parent = anchor

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = Config.Feedback.labelBackgroundTransparency
	label.BackgroundColor3 = Config.Palette.nearBlack
	label.BorderSizePixel = 0
	label.Font = Enum.Font.GothamBold
	label.TextSize = if prominent
		then Config.Geometry.identityLabelTextSize
		else Config.Geometry.labelTextSize
	label.TextColor3 = color
	label.TextStrokeColor3 = Config.Palette.nearBlack
	label.TextStrokeTransparency = Config.Feedback.labelStrokeTransparency
	label.Text = text
	label.TextWrapped = prominent
	label.Parent = billboard

	local outline = Instance.new("UIStroke")
	outline.Color = color
	outline.Thickness = 2
	outline.Transparency = 0.1
	outline.Parent = label
end

local function buildLandmarkMotif(model: Model, sector, frame: CFrame)
	local motifCodes: { [string]: string } = {
		TIDE_SHELF = "WAVE_CREST",
		SUN_QUARRY = "RADIANT_QUARRY",
		MOSS_BASIN = "CANOPY_BASIN",
		EMBER_RUINS = "BROKEN_ARCH",
	}
	local motifCode = motifCodes[sector.Code]
	local motif = WorldParts.createModel(model, "LandmarkMotif", {
		stableId = `PRESENTATION-{sector.Code}-MOTIF`,
		spatialKind = "LandmarkMotif",
		tags = { "LandmarkMotif", sector.Code },
		attributes = {
			PresentationOnly = true,
			SectorId = sector.Id,
			MotifCode = motifCode,
			ReadableAtDistance = true,
		},
	})

	local function motifPart(
		name: string,
		size: Vector3,
		localFrame: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	)
		local scale = Config.Geometry.motifScale
		local scaledFrame = CFrame.new(localFrame.Position * scale)
			* (localFrame - localFrame.Position)
		local part = presentationPart(
			motif,
			name,
			size * scale,
			frame * scaledFrame,
			color,
			material,
			`PRESENTATION-{sector.Code}-MOTIF-{string.upper(name)}`,
			"LandmarkMotifPiece",
			{ "PresentationPrimitive", "LandmarkMotifPiece" },
			{ SectorId = sector.Id, MotifCode = motifCode, ReadableAtDistance = true }
		)
		if shape ~= nil then
			part.Shape = shape
		end
	end

	if sector.Code == "TIDE_SHELF" then
		for index = 1, 3 do
			motifPart(
				`Wave{index}`,
				Vector3.new(28 - index * 3, 4, 5),
				CFrame.new(0, 7 + index * 6, 4 - index * 5)
					* CFrame.Angles(0, 0, math.rad(if index % 2 == 0 then -9 else 9)),
				sector.Color,
				Enum.Material.Neon,
				nil
			)
			motifPart(
				`Foam{index}`,
				Vector3.new(5, 5, 5),
				CFrame.new(11 - index * 7, 12 + index * 6, 1 - index * 5),
				Config.Palette.text,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Ball
			)
		end
		motifPart(
			"TideBeacon",
			Vector3.new(5, 18, 5),
			CFrame.new(0, 13, 10),
			Config.Palette.nearBlack,
			Enum.Material.Slate,
			nil
		)
	elseif sector.Code == "SUN_QUARRY" then
		motifPart(
			"SunCore",
			Vector3.new(18, 18, 18),
			CFrame.new(0, 25, 0),
			sector.Color,
			Enum.Material.Neon,
			Enum.PartType.Ball
		)
		for index = 1, 8 do
			local angle = math.rad((index - 1) * 45)
			motifPart(
				`SunRay{index}`,
				Vector3.new(4, 15, 4),
				CFrame.new(math.sin(angle) * 15, 25 + math.cos(angle) * 15, 0)
					* CFrame.Angles(0, 0, -angle),
				Config.Palette.text,
				Enum.Material.Sandstone,
				nil
			)
		end
	elseif sector.Code == "MOSS_BASIN" then
		motifPart(
			"Basin",
			Vector3.new(7, 30, 30),
			CFrame.new(0, 8, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Config.Palette.nearBlack,
			Enum.Material.Slate,
			Enum.PartType.Cylinder
		)
		for index = 1, 4 do
			local angle = math.rad((index - 1) * 90)
			motifPart(
				`BasinStone{index}`,
				Vector3.new(9, 8 + (index % 2) * 5, 9),
				CFrame.new(math.cos(angle) * 14, 10, math.sin(angle) * 11)
					* CFrame.Angles(0, -angle, math.rad(6 * (index % 2))),
				sector.Color,
				Enum.Material.Slate,
				nil
			)
		end
		motifPart(
			"CanopyTrunk",
			Vector3.new(6, 24, 6),
			CFrame.new(0, 21, 0),
			Config.Palette.stoneBright,
			Enum.Material.Slate,
			nil
		)
		for index = 1, 2 do
			motifPart(
				`Canopy{index}`,
				Vector3.new(22 - index * 3, 14, 18),
				CFrame.new(if index == 1 then -6 else 7, 34 + index * 3, 0),
				sector.Color,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Ball
			)
		end
	elseif sector.Code == "EMBER_RUINS" then
		for index = 1, 2 do
			local side = if index == 1 then -1 else 1
			motifPart(
				`RuinPillar{index}`,
				Vector3.new(9, if index == 1 then 34 else 27, 9),
				CFrame.new(side * 13, if index == 1 then 19 else 15.5, 0)
					* CFrame.Angles(0, 0, math.rad(side * 4)),
				Config.Palette.stoneBright,
				Enum.Material.Slate,
				nil
			)
			motifPart(
				`BrokenLintel{index}`,
				Vector3.new(17, 7, 9),
				CFrame.new(side * 7, 35 - index * 3, 0) * CFrame.Angles(0, 0, math.rad(side * 11)),
				sector.Color,
				Enum.Material.Slate,
				nil
			)
		end
		for index = 1, 3 do
			motifPart(
				`Ember{index}`,
				Vector3.new(4 + index, 8 + index * 2, 4 + index),
				CFrame.new((index - 2) * 8, 8 + index * 3, 7),
				sector.Color,
				Enum.Material.Neon,
				Enum.PartType.Ball
			)
		end
	end
end

local function buildSectorSign(model: Model, sector)
	local panelPosition = sector.Center
		- sector.Center.Unit * Config.Geometry.sectorSignApproachInset
		+ Vector3.new(0, Config.Geometry.sectorSignPanelCenterHeight, 0)
	local panelFrame = CFrame.lookAt(panelPosition, Vector3.new(0, panelPosition.Y, 0))
	local panel = presentationPart(
		model,
		"SectorSignPanel",
		Config.Geometry.sectorSignPanelSize,
		panelFrame,
		Config.World.Colors.sectorSignPanel,
		Config.World.Materials.sectorSignPanel,
		`PRESENTATION-{sector.Code}-SIGN-PANEL`,
		"SectorIdentitySignPanel",
		{ "PresentationPrimitive", "SectorIdentitySignPanel" },
		{
			SectorId = sector.Id,
			IdentityCode = sector.Code,
			CameraFacing = true,
			ReadableAtDistance = true,
		}
	)
	for postIndex = 1, 2 do
		local side = if postIndex == 1 then -1 else 1
		local postHeight = Config.Geometry.sectorSignPostSize.Y
		presentationPart(
			model,
			`SectorSignPost{postIndex}`,
			Config.Geometry.sectorSignPostSize,
			panelFrame
				* CFrame.new(
					side * Config.Geometry.sectorSignPostSpacing,
					-(Config.Geometry.sectorSignPanelSize.Y / 2 + postHeight / 2),
					Config.Geometry.sectorSignPanelSize.Z / 2
				),
			Config.World.Colors.sectorSignSupport,
			Config.World.Materials.sectorSignSupport,
			`PRESENTATION-{sector.Code}-SIGN-POST-{postIndex}`,
			"SectorIdentitySignSupport",
			{ "PresentationPrimitive", "SectorIdentitySignSupport" },
			{ SectorId = sector.Id, CameraFacing = true }
		)
	end

	local surfaceGui = Instance.new("SurfaceGui")
	surfaceGui.Name = "SectorSignSurface"
	surfaceGui.Face = Enum.NormalId.Front
	surfaceGui.CanvasSize = Config.Geometry.sectorSignCanvasSize
	surfaceGui.AlwaysOnTop = true
	surfaceGui.LightInfluence = 0
	surfaceGui:SetAttribute("PresentationOnly", true)
	surfaceGui:SetAttribute("Identity", sector.Code)
	surfaceGui.Parent = panel

	local accent = Instance.new("Frame")
	accent.Name = "AccentBand"
	accent.Size = UDim2.new(1, 0, 0, 48)
	accent.BackgroundColor3 = sector.Color
	accent.BorderSizePixel = 0
	accent.Parent = surfaceGui

	local signTitle = Instance.new("TextLabel")
	signTitle.Name = "Title"
	signTitle.Position = UDim2.fromOffset(52, 92)
	signTitle.Size = UDim2.new(1, -104, 0, 238)
	signTitle.BackgroundTransparency = 1
	signTitle.BorderSizePixel = 0
	signTitle.Font = Enum.Font.GothamBlack
	signTitle.Text = sector.Label
	signTitle.TextColor3 = Config.Palette.text
	signTitle.TextSize = Config.Geometry.sectorSignTitleTextSize
	signTitle.TextStrokeColor3 = Config.Palette.nearBlack
	signTitle.TextStrokeTransparency = 0
	signTitle.Parent = surfaceGui

	local signWayfinding = Instance.new("TextLabel")
	signWayfinding.Name = "Wayfinding"
	signWayfinding.Position = UDim2.fromOffset(52, 360)
	signWayfinding.Size = UDim2.new(1, -104, 0, 140)
	signWayfinding.BackgroundTransparency = 1
	signWayfinding.BorderSizePixel = 0
	signWayfinding.Font = Enum.Font.GothamBold
	signWayfinding.Text = sector.Wayfinding
	signWayfinding.TextColor3 = sector.Color
	signWayfinding.TextSize = Config.Geometry.sectorSignWayfindingTextSize
	signWayfinding.TextStrokeColor3 = Config.Palette.nearBlack
	signWayfinding.TextStrokeTransparency = 0
	signWayfinding.TextWrapped = true
	signWayfinding.Parent = surfaceGui

	local backSurface = surfaceGui:Clone()
	backSurface.Name = "SectorSignSurfaceBack"
	backSurface.Face = Enum.NormalId.Back
	backSurface.Parent = panel

	buildPhysicalText(
		model,
		panel,
		"SectorTitle",
		sector.Label,
		Config.Geometry.sectorSignTitleGlyphPixel,
		5,
		Config.Palette.text
	)
	buildPhysicalText(
		model,
		panel,
		"SectorRoute",
		`{sector.Code} TO ALTAR`,
		Config.Geometry.sectorSignRouteGlyphPixel,
		-7,
		sector.Color
	)
end

local function buildSectorIdentity(parent: Instance, sector)
	local model = WorldParts.createModel(parent, sector.Code, {
		stableId = `PRESENTATION-{sector.Code}`,
		spatialKind = "SectorIdentity",
		tags = { "SectorIdentity", sector.Code },
		attributes = {
			PresentationOnly = true,
			SectorId = sector.Id,
			IdentityCode = sector.Code,
			ReadableAtDistance = true,
		},
	})
	local frame = CFrame.new(sector.Center + Config.Geometry.identityOffset)
		* CFrame.Angles(0, math.rad(sector.Rotation), 0)
	local base = presentationPart(
		model,
		"IdentityBase",
		Config.Geometry.identityBase,
		frame,
		Config.Palette.nearBlack,
		Enum.Material.Slate,
		`PRESENTATION-{sector.Code}-BASE`,
		"SectorIdentityBase",
		{ "PresentationPrimitive" },
		{ SectorId = sector.Id }
	)
	for bladeIndex = 1, sector.Index do
		local lateral = (bladeIndex - (sector.Index + 1) / 2) * Config.Geometry.identityBladeSpacing
		local bladeFrame = frame
			* CFrame.new(lateral, Config.Geometry.identityStem.Y / 2, 0)
			* CFrame.Angles(
				0,
				math.rad((bladeIndex - 1) * Config.Geometry.identityBladeYaw),
				math.rad(
					if bladeIndex % 2 == 0
						then Config.Geometry.identityBladeTilt
						else -Config.Geometry.identityBladeTilt
				)
			)
		presentationPart(
			model,
			`IdentityBlade{bladeIndex}`,
			if bladeIndex == 1 then Config.Geometry.identityStem else Config.Geometry.identityBlade,
			bladeFrame,
			sector.Color,
			if sector.Index == 2 then Enum.Material.Sandstone else Enum.Material.SmoothPlastic,
			`PRESENTATION-{sector.Code}-BLADE-{bladeIndex}`,
			"SectorIdentityBlade",
			{ "PresentationPrimitive" },
			{ SectorId = sector.Id, BladeIndex = bladeIndex }
		)
	end
	addLabel(base, `{sector.Label}\n{sector.Wayfinding}`, sector.Color, sector.Code, false)
	buildSectorSign(model, sector)
	buildLandmarkMotif(model, sector, frame)
end

local function buildSilhouettes(parent: Instance)
	for index, definition in ipairs(Config.Silhouettes) do
		local center = Config.Geometry.silhouetteOrigin
			+ Vector3.new((index - 2) * Config.Geometry.silhouetteSpacing, 0, 0)
		local model = WorldParts.createModel(parent, definition.kind, {
			stableId = `PRESENTATION-{string.upper(definition.kind)}`,
			spatialKind = definition.kind,
			tags = { definition.kind, "GameplaySilhouette" },
			attributes = {
				PresentationOnly = true,
				SilhouetteIndex = index,
				ReadableAtDistance = true,
			},
		})
		presentationPart(
			model,
			"Base",
			Config.Geometry.silhouetteBase,
			CFrame.new(center),
			Config.Palette.nearBlack,
			Enum.Material.Slate,
			`SILHOUETTE-{index}-BASE`,
			definition.kind,
			{ "PresentationPrimitive" },
			nil
		)
		local body = presentationPart(
			model,
			"Body",
			definition.body,
			CFrame.new(center + Vector3.new(0, definition.body.Y / 2, 0)),
			definition.color,
			Enum.Material.SmoothPlastic,
			`SILHOUETTE-{index}-BODY`,
			definition.kind,
			{ "PresentationPrimitive" },
			nil
		)
		body.Shape = definition.bodyShape
		addLabel(body, definition.Label, definition.color, definition.kind, false)
		presentationPart(
			model,
			"Top",
			definition.top,
			CFrame.new(center + Vector3.new(0, definition.body.Y, 0))
				* CFrame.Angles(0, math.rad(definition.topYaw), 0),
			Config.Palette.text,
			Enum.Material.SmoothPlastic,
			`SILHOUETTE-{index}-TOP`,
			definition.kind,
			{ "PresentationPrimitive" },
			nil
		)
		local accent = presentationPart(
			model,
			"CategoryAccent",
			if index == 1
				then Vector3.new(4, 16, 4)
				elseif index == 2 then Vector3.new(28, 3, 5)
				else Vector3.new(5, 5, 18),
			CFrame.new(center + Vector3.new(0, definition.body.Y + definition.top.Y + 4, 0))
				* CFrame.Angles(0, math.rad(definition.topYaw), 0),
			definition.color,
			Enum.Material.Neon,
			`SILHOUETTE-{index}-ACCENT`,
			definition.kind,
			{ "PresentationPrimitive", "SilhouetteAccent" },
			{ ReadableAtDistance = true, CategoryIndex = index }
		)
		if index == 1 then
			accent.Shape = Enum.PartType.Ball
		elseif index == 3 then
			accent.Shape = Enum.PartType.Cylinder
		end
	end
end

local function buildAltarCrown(parent: Instance)
	for index = 1, 4 do
		local angle = math.rad((index - 1) * 90)
		local position = Vector3.new(
			math.cos(angle) * Config.Geometry.altarRibRadius,
			Config.Geometry.altarRib.Y / 2,
			math.sin(angle) * Config.Geometry.altarRibRadius
		)
		local rib = presentationPart(
			parent,
			`AltarRib{index}`,
			Config.Geometry.altarRib,
			CFrame.new(position),
			Config.Palette.text,
			Enum.Material.Marble,
			`PRESENTATION-ALTAR-RIB-{index}`,
			"AltarPresentation",
			{ "AltarPresentation", "PresentationPrimitive" },
			{ FaceIndex = index, ReadableAtDistance = true }
		)
		local sector = Config.Sectors[index]
		local facePosition = position + Vector3.new(0, 4, 0)
		local face = presentationPart(
			parent,
			`AltarFace{index}`,
			Config.Geometry.altarFace,
			CFrame.lookAt(facePosition, Vector3.new(0, facePosition.Y, 0)),
			sector.Color,
			Enum.Material.SmoothPlastic,
			`PRESENTATION-ALTAR-FACE-{index}`,
			"AltarFace",
			{ "AltarPresentation", "PresentationPrimitive" },
			{ FaceIndex = index, SectorId = sector.Id, ReadableAtDistance = true }
		)
		addLabel(
			face,
			`ALTAR FACE {index} • {sector.Label}`,
			sector.Color,
			`AltarFace{index}`,
			false
		)
		rib:SetAttribute("FaceLabel", sector.Label)
		local faceBeacon = presentationPart(
			parent,
			`AltarFaceBeacon{index}`,
			Vector3.new(6, 6, 6),
			CFrame.new(facePosition + Vector3.new(0, 12, 0)),
			sector.Color,
			Enum.Material.Neon,
			`PRESENTATION-ALTAR-FACE-BEACON-{index}`,
			"AltarFace",
			{ "AltarPresentation", "PresentationPrimitive" },
			{ FaceIndex = index, SectorId = sector.Id, ReadableAtDistance = true }
		)
		faceBeacon.Shape = Enum.PartType.Ball
	end
	presentationPart(
		parent,
		"AltarCrown",
		Config.Geometry.altarCrown,
		CFrame.new(0, Config.Geometry.altarRib.Y, 0),
		Config.Palette.amber,
		Enum.Material.SmoothPlastic,
		"PRESENTATION-ALTAR-CROWN",
		"AltarPresentation",
		{ "AltarPresentation", "PresentationPrimitive" },
		{ DetailLevel = 2, ReadableAtDistance = true }
	)
	presentationPart(
		parent,
		"AltarCrownCross",
		Vector3.new(
			Config.Geometry.altarCrown.Z,
			Config.Geometry.altarCrown.Y,
			Config.Geometry.altarCrown.X
		),
		CFrame.new(0, Config.Geometry.altarRib.Y, 0),
		Config.Palette.amber,
		Enum.Material.Neon,
		"PRESENTATION-ALTAR-CROWN-CROSS",
		"AltarPresentation",
		{ "AltarPresentation", "PresentationPrimitive" },
		{ DetailLevel = 2, ReadableAtDistance = true }
	)
end

local function buildFootprintRails(
	parent: Instance,
	center: Vector3,
	extent: number,
	color: Color3,
	prefix: string
)
	local thickness = Config.Geometry.telegraphRailThickness
	local railLength = extent + thickness * 2
	for railIndex = 1, 4 do
		local horizontal = railIndex <= 2
		local side = if railIndex % 2 == 1 then -1 else 1
		local offset = if horizontal
			then Vector3.new(0, 0, side * extent / 2)
			else Vector3.new(side * extent / 2, 0, 0)
		presentationPart(
			parent,
			`FootprintRail{railIndex}`,
			if horizontal
				then Vector3.new(railLength, 0.7, thickness)
				else Vector3.new(thickness, 0.7, railLength),
			CFrame.new(center + offset),
			color,
			Enum.Material.Neon,
			`PRESENTATION-{prefix}-FOOTPRINT-RAIL-{railIndex}`,
			"MandatoryTelegraphFootprint",
			{ "PresentationPrimitive", "MandatoryTelegraphFootprint" },
			{
				ShapeVersion = "v1",
				TimingScale = 1,
				SkinInvariant = true,
			}
		)
	end
end

local function buildMandatoryWarningPanel(
	parent: Instance,
	name: string,
	position: Vector3,
	lookAt: Vector3,
	text: string,
	color: Color3,
	stablePrefix: string
)
	local panelPosition = position
		+ Vector3.new(0, Config.Geometry.mandatoryWarningPanelCenterHeight, 0)
	local panel = presentationPart(
		parent,
		name,
		Config.Geometry.mandatoryWarningPanelSize,
		CFrame.lookAt(panelPosition, Vector3.new(lookAt.X, panelPosition.Y, lookAt.Z)),
		Config.World.Colors.sectorSignPanel,
		Config.World.Materials.sectorSignPanel,
		`PRESENTATION-{stablePrefix}-WARNING-PANEL`,
		"MandatoryWarningPanel",
		{ "PresentationPrimitive", "MandatoryWarningPanel" },
		{ ReadableAtDistance = true, SkinInvariant = true, TimingScale = 1 }
	)

	local surface = Instance.new("SurfaceGui")
	surface.Name = "WarningPanelSurface"
	surface.Face = Enum.NormalId.Front
	surface.CanvasSize = Config.Geometry.mandatoryWarningCanvasSize
	surface.AlwaysOnTop = true
	surface.LightInfluence = 0
	surface:SetAttribute("PresentationOnly", true)
	surface.Parent = panel

	local accent = Instance.new("Frame")
	accent.Name = "WarningAccent"
	accent.Size = UDim2.new(1, 0, 0, 36)
	accent.BackgroundColor3 = color
	accent.BorderSizePixel = 0
	accent.Parent = surface

	local warningTitle = Instance.new("TextLabel")
	warningTitle.Name = "WarningTitle"
	warningTitle.Position = UDim2.fromOffset(32, 52)
	warningTitle.Size = UDim2.new(1, -64, 1, -78)
	warningTitle.BackgroundTransparency = 1
	warningTitle.BorderSizePixel = 0
	warningTitle.Font = Enum.Font.GothamBlack
	warningTitle.Text = text
	warningTitle.TextColor3 = color
	warningTitle.TextSize = Config.Geometry.mandatoryWarningTextSize
	warningTitle.TextStrokeColor3 = Config.Palette.nearBlack
	warningTitle.TextStrokeTransparency = 0
	warningTitle.TextWrapped = true
	warningTitle.Parent = surface

	local backSurface = surface:Clone()
	backSurface.Name = "WarningPanelSurfaceBack"
	backSurface.Face = Enum.NormalId.Back
	backSurface.Parent = panel

	buildPhysicalText(
		parent,
		panel,
		"Warning",
		if stablePrefix == "TRAP" then "TRAP KEEP CLEAR" else "ARENA EDGE",
		Config.Geometry.mandatoryWarningGlyphPixel,
		0,
		color
	)
end

local function buildTelegraphWitnesses(parent: Instance)
	local trapWarning = presentationPart(
		parent,
		"TrapWarning",
		Config.Geometry.telegraphTrap,
		CFrame.new(Config.Geometry.trapWitnessPosition),
		Config.Telegraphs.TrapWarning.color,
		Enum.Material.Neon,
		"PRESENTATION-TRAP-WARNING",
		"MandatoryTelegraph",
		{ "MandatoryTelegraph", "TrapWarning" },
		{
			Footprint = Config.Telegraphs.TrapWarning.footprint,
			TimingScale = Config.Telegraphs.TrapWarning.timingScale,
			ShapeVersion = "v1",
			SkinInvariant = true,
			ReadableAtDistance = true,
		}
	)
	addLabel(
		trapWarning,
		Config.Telegraphs.TrapWarning.label,
		Config.Telegraphs.TrapWarning.color,
		"TrapWarningAssist",
		true
	)
	buildFootprintRails(
		parent,
		Config.Geometry.trapWitnessPosition,
		Config.Telegraphs.TrapWarning.footprint,
		Config.Telegraphs.TrapWarning.color,
		"TRAP"
	)
	buildMandatoryWarningPanel(
		parent,
		"TrapWarningPanel",
		Config.Geometry.trapWitnessPosition,
		Vector3.zero,
		Config.Telegraphs.TrapWarning.WarningLabel,
		Config.Telegraphs.TrapWarning.color,
		"TRAP"
	)
	for index = 1, 4 do
		local x = if index <= 2 then -1 else 1
		local z = if index % 2 == 1 then -1 else 1
		presentationPart(
			parent,
			`TrapPylon{index}`,
			Vector3.new(3, 12, 3),
			CFrame.new(Config.Geometry.trapWitnessPosition + Vector3.new(x * 15, 6, z * 15)),
			Config.Telegraphs.TrapWarning.color,
			Enum.Material.Neon,
			`PRESENTATION-TRAP-PYLON-{index}`,
			"MandatoryTelegraphMarker",
			{ "PresentationPrimitive", "TrapWarningMarker" },
			{ ReadableAtDistance = true, ShapeVersion = "v1", SkinInvariant = true }
		)
	end
	local arenaBoundary = presentationPart(
		parent,
		"ArenaBoundary",
		Config.Geometry.telegraphBoundary,
		CFrame.new(Config.Geometry.arenaWitnessPosition),
		Config.Telegraphs.ArenaBoundary.color,
		Enum.Material.Neon,
		"PRESENTATION-ARENA-BOUNDARY",
		"MandatoryTelegraph",
		{ "MandatoryTelegraph", "ArenaBoundary" },
		{
			Footprint = Config.Telegraphs.ArenaBoundary.footprint,
			TimingScale = Config.Telegraphs.ArenaBoundary.timingScale,
			ShapeVersion = "v1",
			SkinInvariant = true,
			ReadableAtDistance = true,
		}
	)
	addLabel(
		arenaBoundary,
		Config.Telegraphs.ArenaBoundary.label,
		Config.Telegraphs.ArenaBoundary.color,
		"ArenaBoundaryAssist",
		true
	)
	buildFootprintRails(
		parent,
		Vector3.new(
			Config.Geometry.arenaWitnessPosition.X,
			0.35,
			Config.Geometry.arenaWitnessPosition.Z
		),
		Config.Telegraphs.ArenaBoundary.footprint,
		Config.Telegraphs.ArenaBoundary.color,
		"ARENA-BOUNDARY"
	)
	buildMandatoryWarningPanel(
		parent,
		"ArenaBoundaryWarningPanel",
		Config.Geometry.arenaWitnessPosition,
		Config.ArenaTelegraph.center,
		Config.Telegraphs.ArenaBoundary.WarningLabel,
		Config.Telegraphs.ArenaBoundary.color,
		"ARENA-BOUNDARY"
	)
	for index = 1, 2 do
		local side = if index == 1 then -1 else 1
		presentationPart(
			parent,
			`ArenaBoundaryPylon{index}`,
			Vector3.new(5, 24, 7),
			CFrame.new(Config.Geometry.arenaWitnessPosition + Vector3.new(side * 24, 5, 0)),
			Config.Telegraphs.ArenaBoundary.color,
			Enum.Material.Neon,
			`PRESENTATION-ARENA-BOUNDARY-PYLON-{index}`,
			"MandatoryTelegraphMarker",
			{ "PresentationPrimitive", "ArenaBoundaryMarker" },
			{ ReadableAtDistance = true, ShapeVersion = "v1", SkinInvariant = true }
		)
	end
end

local function launchLabel(
	parent: Instance,
	name: string,
	text: string,
	position: UDim2,
	size: UDim2,
	textSize: number,
	color: Color3,
	zIndex: number
)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Position = position
	label.Size = size
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = Enum.Font.GothamBold
	label.Text = text
	label.TextColor3 = color
	label.TextSize = textSize
	label.TextStrokeColor3 = Config.Palette.nearBlack
	label.TextStrokeTransparency = 0
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.ZIndex = zIndex
	label.Parent = parent
end

local function buildLaunchSurface(parent: Instance)
	local anchor = presentationPart(
		parent,
		"LaunchSurface",
		Config.Launch.anchorSize,
		CFrame.new(Config.Launch.position),
		Config.Palette.nearBlack,
		Enum.Material.Slate,
		Config.Launch.stableId,
		"LaunchPresentationSurface",
		{ "LaunchPresentationSurface", "PresentationPrimitive" },
		{
			RenderMode = Config.Launch.renderMode,
			ManifestKey = Config.Launch.manifestKey,
			ReadableAtDistance = true,
		}
	)
	anchor.Transparency = 1
	anchor:SetAttribute("BaseTransparency", 1)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "LaunchBillboard"
	billboard.Size = Config.Launch.canvasSize
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = Config.Launch.maxDistance
	billboard.LightInfluence = 0
	billboard:SetAttribute("PresentationOnly", true)
	billboard:SetAttribute("ManifestKey", Config.Launch.manifestKey)
	billboard.Parent = anchor

	local card = Instance.new("Frame")
	card.Name = "LaunchCard"
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Config.Palette.nearBlack
	card.BackgroundTransparency = 0.04
	card.BorderSizePixel = 0
	card.ZIndex = 1
	card.Parent = billboard

	local outline = Instance.new("UIStroke")
	outline.Color = Config.Palette.text
	outline.Thickness = 6
	outline.Transparency = 0.08
	outline.Parent = card

	for index, sector in ipairs(Config.Sectors) do
		local bar = Instance.new("Frame")
		bar.Name = `SectorBar{index}`
		bar.Position = UDim2.fromScale((index - 1) * 0.25, 0)
		bar.Size = UDim2.new(0.25, 0, 0, 26)
		bar.BackgroundColor3 = sector.Color
		bar.BorderSizePixel = 0
		bar.ZIndex = 2
		bar.Parent = card
	end

	launchLabel(
		card,
		"Eyebrow",
		"FOUR BIOMES • ONE ALTAR • ONE ARENA",
		UDim2.fromOffset(48, 70),
		UDim2.new(1, -96, 0, 44),
		26,
		Config.Palette.amber,
		3
	)
	launchLabel(
		card,
		"Title",
		Config.Launch.title,
		UDim2.fromOffset(48, 120),
		UDim2.new(1, -96, 0, 180),
		96,
		Config.Palette.text,
		3
	)
	launchLabel(
		card,
		"Tagline",
		Config.Launch.tagline,
		UDim2.fromOffset(48, 314),
		UDim2.new(1, -96, 0, 80),
		42,
		Config.Palette.cyan,
		3
	)
	launchLabel(
		card,
		"Route",
		"TIDE  •  SUN  •  MOSS  •  EMBER",
		UDim2.fromOffset(48, 418),
		UDim2.new(1, -96, 0, 56),
		28,
		Config.Palette.text,
		3
	)
end

function PresentationWorldBuilder.build(root: Instance)
	local presentation = WorldParts.createModel(root, "Presentation", {
		stableId = "PRESENTATION-ROOT",
		spatialKind = "PresentationRoot",
		tags = { "FoodChainPresentation" },
		attributes = { PresentationOnly = true, PresentationVersion = Config.Version },
	})
	local sectors = WorldParts.createModel(presentation, "SectorIdentities", {
		stableId = "PRESENTATION-SECTORS",
		spatialKind = "PresentationGroup",
		tags = { "PresentationGroup" },
		attributes = { PresentationOnly = true },
	})
	for _, sector in ipairs(Config.Sectors) do
		buildSectorIdentity(sectors, sector)
	end
	local silhouettes = WorldParts.createModel(presentation, "Silhouettes", {
		stableId = "PRESENTATION-SILHOUETTES",
		spatialKind = "PresentationGroup",
		tags = { "PresentationGroup" },
		attributes = { PresentationOnly = true },
	})
	buildSilhouettes(silhouettes)
	buildAltarCrown(presentation)
	buildTelegraphWitnesses(presentation)
	buildLaunchSurface(presentation)
	return presentation
end

return table.freeze(PresentationWorldBuilder)
