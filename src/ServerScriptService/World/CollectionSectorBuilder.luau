--!strict

local Config = require(script.Parent.WorldConfig)
local WorldParts = require(script.Parent.WorldParts)

local CollectionSectorBuilder = {}

local function direction(angleDegrees: number): Vector3
	local angle = math.rad(angleDegrees)
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

local function cylinderCFrame(position: Vector3): CFrame
	return CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
end

local function buildSector(parent: Instance, sector)
	local sectorModel = WorldParts.createModel(parent, sector.DisplayName, {
		stableId = `SECTOR-{sector.Id}`,
		spatialKind = "Sector",
		tags = { "CollectionSector" },
		attributes = { SectorId = sector.Id },
	})
	local sectorFrame = CFrame.new(sector.Center)
		* CFrame.Angles(0, math.rad(sector.RotationDegrees), 0)
	WorldParts.createPart(sectorModel, {
		name = "SectorFloor",
		size = Config.Collection.SectorSize,
		cframe = sectorFrame * CFrame.new(0, 0.25, 0),
		color = sector.Color,
		material = sector.Material,
		metadata = {
			stableId = `SECTOR-FLOOR-{sector.Id}`,
			spatialKind = "SectorFloor",
			tags = { "WalkableSurface" },
			attributes = { SectorId = sector.Id },
		},
	})

	for index, offset in ipairs(Config.SocketOffsets) do
		local position = (sectorFrame * CFrame.new(offset + Vector3.new(0, 0.68, 0))).Position
		WorldParts.createPart(sectorModel, {
			name = `PickupSocket{string.format("%02d", index)}`,
			size = Vector3.new(0.35, 4, 4),
			cframe = cylinderCFrame(position),
			color = sector.Accent,
			material = Enum.Material.Neon,
			transparency = 0.15,
			canCollide = false,
			canTouch = false,
			canQuery = false,
			metadata = {
				stableId = `SOCKET-{sector.ShortId}-{string.format("%02d", index)}`,
				spatialKind = "PickupSocket",
				tags = { "PickupSocket" },
				attributes = { SectorId = sector.Id, SocketIndex = index },
			},
		})
	end

	local safePosition = direction(sector.AngleDegrees) * Config.Collection.SafeAnchorRadius
	WorldParts.createPart(sectorModel, {
		name = "SafeAnchor",
		size = Vector3.new(0.25, 10, 10),
		cframe = cylinderCFrame(safePosition + Vector3.new(0, 0.65, 0)),
		color = sector.Accent,
		material = Enum.Material.Neon,
		transparency = 0.35,
		canCollide = false,
		canTouch = false,
		canQuery = false,
		metadata = {
			stableId = `SAFE-{sector.Id}`,
			spatialKind = "SectorSafeAnchor",
			tags = { "SectorSafeAnchor", "TeleportTarget", "ForbiddenTrapSurface" },
			attributes = { SectorId = sector.Id, ForbiddenTrapSurface = true },
		},
	})

	local approachPosition = direction(sector.AngleDegrees) * Config.Collection.ApproachRadius
	WorldParts.createPart(sectorModel, {
		name = "AltarApproach",
		size = Vector3.new(8, 0.2, 8),
		cframe = CFrame.new(approachPosition + Vector3.new(0, 0.6, 0)),
		color = sector.Accent,
		material = Enum.Material.SmoothPlastic,
		canCollide = false,
		canTouch = false,
		canQuery = false,
		metadata = {
			stableId = `APPROACH-{sector.Id}`,
			spatialKind = "SectorApproach",
			tags = { "SectorApproach", "ForbiddenTrapSurface" },
			attributes = { SectorId = sector.Id, ForbiddenTrapSurface = true },
		},
	})

	local exitPosition = direction(sector.AngleDegrees) * 246
	WorldParts.createPart(sectorModel, {
		name = "SectorExit",
		size = Vector3.new(12, 0.2, 12),
		cframe = CFrame.new(exitPosition + Vector3.new(0, 0.6, 0)),
		color = sector.Accent,
		material = Enum.Material.Neon,
		canCollide = false,
		canTouch = false,
		canQuery = false,
		metadata = {
			stableId = `EXIT-{sector.Id}`,
			spatialKind = "SectorExit",
			tags = { "CollectionExit", "ForbiddenTrapSurface" },
			attributes = { SectorId = sector.Id, ForbiddenTrapSurface = true },
		},
	})

	for index, localPosition in ipairs({
		Vector3.new(-72, 6, 44),
		Vector3.new(72, 9, 50),
		Vector3.new(65, 4, -58),
	}) do
		local height = localPosition.Y * 2
		local worldPosition = (sectorFrame * CFrame.new(localPosition)).Position
		WorldParts.createPart(sectorModel, {
			name = `Landmark{index}`,
			size = Vector3.new(9, height, 9),
			cframe = CFrame.new(worldPosition),
			color = sector.Accent,
			material = sector.Material,
			metadata = {
				stableId = `LANDMARK-{sector.ShortId}-{index}`,
				spatialKind = "SectorLandmark",
				tags = { "SectorLandmark" },
				attributes = { SectorId = sector.Id },
			},
		})
	end
end

function CollectionSectorBuilder.build(parent: Instance)
	for _, sector in ipairs(Config.Sectors) do
		buildSector(parent, sector)
	end
end

return table.freeze(CollectionSectorBuilder)
