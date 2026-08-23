--!strict

local Config = require(script.Parent.WorldConfig)
local WorldParts = require(script.Parent.WorldParts)

local AltarWorldBuilder = {}
local Presentation = Config.Presentation

local function direction(angleDegrees: number): Vector3
	local angle = math.rad(angleDegrees)
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

local function cylinderCFrame(position: Vector3): CFrame
	return CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
end

local function routeArcAngles(sourceDegrees: number, targetDegrees: number): { number }
	local delta = (targetDegrees - sourceDegrees + 540) % 360 - 180
	if delta == -180 then
		delta = 180
	end
	local angles = { sourceDegrees }
	local sign = if delta < 0 then -1 else 1
	for offset = 45, math.abs(delta), 45 do
		table.insert(angles, sourceDegrees + sign * offset)
	end
	return angles
end

local function routePositions(sourceDegrees: number, targetDegrees: number): { Vector3 }
	local positions = {
		direction(sourceDegrees) * Config.Collection.ApproachRadius
			+ Vector3.new(0, Presentation.Geometry.routeWaypointHeight, 0),
		direction(sourceDegrees) * Config.Altar.RouteRingRadius
			+ Vector3.new(0, Presentation.Geometry.routeWaypointHeight, 0),
	}
	local angles = routeArcAngles(sourceDegrees, targetDegrees)
	for index = 2, #angles do
		table.insert(
			positions,
			direction(angles[index]) * Config.Altar.RouteRingRadius
				+ Vector3.new(0, Presentation.Geometry.routeWaypointHeight, 0)
		)
	end
	table.insert(
		positions,
		direction(targetDegrees) * Config.Altar.FaceRadius
			+ Vector3.new(0, Presentation.Geometry.routeWaypointHeight, 0)
	)
	return positions
end

local function buildRoutes(parent: Instance)
	for _, sector in ipairs(Config.Sectors) do
		for _, face in ipairs(Config.Faces) do
			local routeId = `R-{sector.Id}-{face.Id}`
			local positions = routePositions(sector.AngleDegrees, face.AngleDegrees)
			local route = WorldParts.createModel(parent, routeId, {
				stableId = routeId,
				spatialKind = "MandatoryRoute",
				tags = { "MandatoryRoute" },
				attributes = {
					SectorId = sector.Id,
					FaceId = face.Id,
					WaypointCount = #positions,
				},
			})
			for index, position in ipairs(positions) do
				WorldParts.createPart(route, {
					name = `Waypoint{string.format("%02d", index)}`,
					size = Presentation.Geometry.routeWaypointSize,
					cframe = CFrame.new(position),
					color = Presentation.Colors.routeWaypoint,
					material = Presentation.Materials.routeWaypoint,
					transparency = 1,
					canCollide = false,
					canTouch = false,
					canQuery = false,
					castShadow = false,
					metadata = {
						stableId = `{routeId}-W{string.format("%02d", index)}`,
						spatialKind = "RouteWaypoint",
						tags = { "RouteWaypoint" },
						attributes = { RouteId = routeId, WaypointIndex = index },
					},
				})
			end
		end
	end
end

function AltarWorldBuilder.build(parent: Instance)
	local altar = WorldParts.createModel(parent, "CentralAltar", {
		stableId = "ALTAR-COMPLEX",
		spatialKind = "AltarComplex",
		tags = { "AltarComplex" },
		attributes = { FaceCount = 4 },
	})
	WorldParts.createPart(altar, {
		name = "AltarPlatform",
		size = Vector3.new(
			Presentation.Geometry.altarPlatformThickness,
			Config.Altar.PlatformDiameter,
			Config.Altar.PlatformDiameter
		),
		cframe = cylinderCFrame(Vector3.new(0, 0.5, 0)),
		color = Presentation.Colors.altarPlatform,
		material = Presentation.Materials.altarPlatform,
		canCollide = false,
		metadata = {
			stableId = "ALTAR-PLATFORM",
			spatialKind = "AltarPlatform",
			tags = { "WalkableSurface" },
		},
	})
	WorldParts.createPart(altar, {
		name = "AltarBeacon",
		size = Presentation.Geometry.altarBeaconSize,
		cframe = cylinderCFrame(Vector3.new(0, Presentation.Geometry.altarBeaconHeight, 0)),
		color = Presentation.Colors.altarBeacon,
		material = Presentation.Materials.altarBeacon,
		metadata = {
			stableId = "ALTAR-BEACON",
			spatialKind = "AltarBeacon",
			tags = { "AltarLandmark", "ForbiddenTrapSurface" },
			attributes = { BlocksMandatoryRoute = true, ForbiddenTrapSurface = true },
		},
	})

	for _, face in ipairs(Config.Faces) do
		local position = direction(face.AngleDegrees) * Config.Altar.FaceRadius
			+ Vector3.new(0, Presentation.Geometry.altarFaceHeight, 0)
		WorldParts.createPart(altar, {
			name = face.Id,
			size = Presentation.Geometry.altarFaceSize,
			cframe = CFrame.lookAt(position, Vector3.new(0, position.Y, 0)),
			color = Presentation.Colors.altarFace,
			material = Presentation.Materials.altarFace,
			canCollide = false,
			canTouch = false,
			canQuery = false,
			metadata = {
				stableId = face.Id,
				spatialKind = "AltarFace",
				tags = { "AltarFace", "ForbiddenTrapSurface" },
				attributes = { FaceIndex = face.Index, ForbiddenTrapSurface = true },
			},
		})
	end

	for index = 1, Config.Altar.TrapPadCount do
		local angleDegrees = 15 + (index - 1) * 30
		local position = direction(angleDegrees) * Config.Altar.TrapRadius
			+ Vector3.new(0, Presentation.Geometry.trapPadHeight, 0)
		WorldParts.createPart(altar, {
			name = `TrapPad{string.format("%02d", index)}`,
			size = Presentation.Geometry.trapPadSize,
			cframe = CFrame.new(position) * CFrame.Angles(0, math.rad(-angleDegrees), 0),
			color = Presentation.Colors.trapPad,
			material = Presentation.Materials.trapPad,
			transparency = 0.18,
			metadata = {
				stableId = `TRAP-PAD-{string.format("%02d", index)}`,
				spatialKind = "TrapPad",
				tags = { "TrapPad" },
				attributes = { TrapPadIndex = index, ForbiddenTrapSurface = false },
			},
		})
	end

	for _, sector in ipairs(Config.Sectors) do
		local lanePosition = direction(sector.AngleDegrees) * Presentation.Geometry.walkwayRadius
			+ Vector3.new(0, Presentation.Geometry.walkwayHeight, 0)
		WorldParts.createPart(altar, {
			name = `MandatoryWalkway{sector.Id}`,
			size = Presentation.Geometry.walkwaySize,
			cframe = CFrame.lookAt(
				lanePosition,
				direction(sector.AngleDegrees) * Presentation.Geometry.walkwayLookRadius
			),
			color = sector.Accent,
			material = Presentation.Materials.mandatoryWalkway,
			transparency = 0.25,
			canCollide = false,
			canTouch = false,
			canQuery = false,
			metadata = {
				stableId = `WALKWAY-{sector.Id}`,
				spatialKind = "MandatoryWalkway",
				tags = { "MandatoryWalkway", "ForbiddenTrapSurface" },
				attributes = { SectorId = sector.Id, ForbiddenTrapSurface = true },
			},
		})
	end
	buildRoutes(altar)
end

return table.freeze(AltarWorldBuilder)
