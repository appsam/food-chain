--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Presentation.PresentationConfig)
local WorldParts = require(script.Parent.WorldParts)

local PresentationWorldBuilder = {}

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

local function addLabel(
	anchor: BasePart,
	text: string,
	color: Color3,
	identity: string,
	colorAssistOnly: boolean
)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = if colorAssistOnly then "AssistLabel" else "IdentityLabel"
	billboard.Size = Config.Geometry.labelSize
	billboard.StudsOffset = if colorAssistOnly
		then Config.Geometry.labelStudsOffset
		else Config.Geometry.labelOffset
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = Config.Geometry.labelMaxDistance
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
	label.TextSize = Config.Geometry.labelTextSize
	label.TextColor3 = color
	label.TextStrokeColor3 = Config.Palette.nearBlack
	label.TextStrokeTransparency = Config.Feedback.labelStrokeTransparency
	label.Text = text
	label.Parent = billboard

	local outline = Instance.new("UIStroke")
	outline.Color = color
	outline.Thickness = 2
	outline.Transparency = 0.1
	outline.Parent = label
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
	addLabel(base, sector.Label, sector.Color, sector.Code, false)
end

local function buildSilhouettes(parent: Instance)
	for index, definition in ipairs(Config.Silhouettes) do
		local center = Config.Geometry.silhouetteOrigin
			+ Vector3.new((index - 2) * Config.Geometry.silhouetteSpacing, 0, 0)
		local model = WorldParts.createModel(parent, definition.kind, {
			stableId = `PRESENTATION-{string.upper(definition.kind)}`,
			spatialKind = definition.kind,
			tags = { definition.kind, "GameplaySilhouette" },
			attributes = { PresentationOnly = true, SilhouetteIndex = index },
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
			{ FaceIndex = index }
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
			{ FaceIndex = index, SectorId = sector.Id }
		)
		addLabel(
			face,
			`ALTAR FACE {index} • {sector.Label}`,
			sector.Color,
			`AltarFace{index}`,
			false
		)
		rib:SetAttribute("FaceLabel", sector.Label)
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
		{ DetailLevel = 2 }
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
		}
	)
	addLabel(
		trapWarning,
		Config.Telegraphs.TrapWarning.WarningLabel,
		Config.Telegraphs.TrapWarning.color,
		"TrapWarning",
		false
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
		}
	)
	addLabel(
		arenaBoundary,
		Config.Telegraphs.ArenaBoundary.WarningLabel,
		Config.Telegraphs.ArenaBoundary.color,
		"ArenaBoundary",
		false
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
	return presentation
end

return table.freeze(PresentationWorldBuilder)
