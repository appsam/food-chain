--!strict

local Config = require(script.Parent.WorldConfig)
local WorldParts = require(script.Parent.WorldParts)

local ArenaWorldBuilder = {}
local Presentation = Config.Presentation

local function direction(index: number): Vector3
	local angle = math.rad((index - 1) * 30)
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

local function cylinderCFrame(position: Vector3): CFrame
	return CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
end

local function directionId(index: number): string
	return `A{string.format("%02d", index)}`
end

local function buildArenaMarkers(arena: Instance)
	for index = 1, Config.Arena.DirectionCount do
		local vector = direction(index)
		local id = directionId(index)
		local corridorCenter = Config.Arena.Center
			+ vector * Presentation.Geometry.arenaCorridorRadius
			+ Vector3.new(0, Presentation.Geometry.arenaCorridorHeight, 0)
		WorldParts.createPart(arena, {
			name = `Corridor{id}`,
			size = Presentation.Geometry.arenaCorridorSize,
			cframe = CFrame.lookAt(corridorCenter, corridorCenter + vector),
			color = Config.Arena.CorridorColor,
			material = Presentation.Materials.arenaCorridor,
			transparency = 0.22,
			canCollide = false,
			canTouch = false,
			canQuery = false,
			metadata = {
				stableId = `CORRIDOR-{id}`,
				spatialKind = "ArenaCorridor",
				tags = { "ArenaCorridor" },
				attributes = {
					DirectionId = id,
					MinimumRadius = Config.Arena.CorridorMinimumRadius,
					MaximumRadius = Config.Arena.CorridorMaximumRadius,
				},
			},
		})

		local spawnPosition = Config.Arena.Center + vector * Config.Arena.SpawnRadius
		WorldParts.createPart(arena, {
			name = `Spawn{id}`,
			size = Presentation.Geometry.arenaSpawnSize,
			cframe = cylinderCFrame(
				spawnPosition + Vector3.new(0, Presentation.Geometry.arenaSpawnHeight, 0)
			),
			color = Presentation.Colors.arenaSpawn,
			material = Presentation.Materials.arenaSpawn,
			transparency = 0.08,
			canCollide = false,
			canTouch = false,
			canQuery = false,
			metadata = {
				stableId = id,
				spatialKind = "ArenaSpawn",
				tags = { "ArenaSpawn", "TeleportTarget", "ForbiddenTrapSurface" },
				attributes = {
					DirectionId = id,
					DirectionIndex = index,
					Radius = Config.Arena.SpawnRadius,
					ForbiddenTrapSurface = true,
				},
			},
		})

		local projectionPosition = Config.Arena.Center + vector * Config.Arena.ProjectionRadius
		WorldParts.createPart(arena, {
			name = `Projection{id}`,
			size = Presentation.Geometry.arenaProjectionSize,
			cframe = cylinderCFrame(
				projectionPosition + Vector3.new(0, Presentation.Geometry.arenaProjectionHeight, 0)
			),
			color = Presentation.Colors.arenaProjection,
			material = Presentation.Materials.arenaProjection,
			transparency = 0.3,
			canCollide = false,
			canTouch = false,
			canQuery = false,
			metadata = {
				stableId = `P-{id}`,
				spatialKind = "ArenaProjection",
				tags = { "ArenaProjection", "TeleportTarget", "ForbiddenTrapSurface" },
				attributes = {
					DirectionId = id,
					DirectionIndex = index,
					Radius = Config.Arena.ProjectionRadius,
					SafeRadius = Config.Arena.LateSafeRadius,
					ForbiddenTrapSurface = true,
				},
			},
		})

		local blockerAngle = math.rad((index - 1) * 30 + 15)
		local blockerVector = Vector3.new(math.cos(blockerAngle), 0, math.sin(blockerAngle))
		local blockerPosition = Config.Arena.Center
			+ blockerVector * Presentation.Geometry.arenaBlockerRadius
			+ Vector3.new(0, Presentation.Geometry.arenaBlockerHeight, 0)
		WorldParts.createPart(arena, {
			name = `SightBlocker{id}`,
			size = Presentation.Geometry.arenaBlockerSize,
			cframe = CFrame.lookAt(
				blockerPosition,
				Config.Arena.Center + Vector3.new(0, Presentation.Geometry.arenaBlockerHeight, 0)
			),
			color = Presentation.Colors.arenaBlocker,
			material = Presentation.Materials.arenaBlocker,
			metadata = {
				stableId = `LOS-{id}`,
				spatialKind = "LineOfSightBlocker",
				tags = { "LineOfSightBlocker" },
				attributes = { DirectionGapIndex = index, BlocksLineOfSight = true },
			},
		})
	end
end

local function buildBoundary(arena: Instance)
	for index = 1, 36 do
		local angle = math.rad((index - 1) * 10)
		local vector = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local position = Config.Arena.Center
			+ vector * Presentation.Geometry.arenaBoundaryRadius
			+ Vector3.new(0, Presentation.Geometry.arenaBoundaryHeight, 0)
		WorldParts.createPart(arena, {
			name = `Boundary{string.format("%02d", index)}`,
			size = Presentation.Geometry.arenaBoundarySize,
			cframe = CFrame.lookAt(
				position,
				Config.Arena.Center + Vector3.new(0, Presentation.Geometry.arenaBoundaryHeight, 0)
			),
			color = Config.Arena.BoundaryColor,
			material = Presentation.Materials.arenaBoundary,
			transparency = 0.1,
			metadata = {
				stableId = `ARENA-BOUNDARY-{string.format("%02d", index)}`,
				spatialKind = "ArenaBoundary",
				tags = { "ArenaBoundary", "ForbiddenTrapSurface" },
				attributes = { ForbiddenTrapSurface = true },
			},
		})
	end
end

local function buildSupport(root: Instance)
	local support = WorldParts.createModel(root, "RoundSupport", {
		stableId = "ROUND-SUPPORT",
		spatialKind = "RoundSupport",
		tags = { "RoundSupport" },
	})
	WorldParts.createPart(support, {
		name = "LobbyPlatform",
		size = Presentation.Geometry.lobbyPlatformSize,
		cframe = CFrame.new(Config.Support.LobbyCenter + Vector3.new(0, -1, 0)),
		color = Presentation.Colors.lobbyPlatform,
		material = Presentation.Materials.lobbyPlatform,
		metadata = {
			stableId = "LOBBY-PLATFORM",
			spatialKind = "LobbyPlatform",
			tags = { "WalkableSurface" },
		},
	})
	WorldParts.createPart(support, {
		name = "LobbySpawn",
		size = Presentation.Geometry.lobbySpawnSize,
		cframe = cylinderCFrame(Config.Support.LobbyCenter + Vector3.new(0, 0.2, 0)),
		color = Presentation.Colors.lobbySpawn,
		material = Presentation.Materials.lobbySpawn,
		canCollide = false,
		canTouch = false,
		canQuery = false,
		metadata = {
			stableId = "LOBBY-SPAWN",
			spatialKind = "Lobby",
			tags = { "Lobby", "TeleportTarget", "ForbiddenTrapSurface" },
			attributes = { ForbiddenTrapSurface = true },
		},
	})
	WorldParts.createPart(support, {
		name = "StagingPlatform",
		size = Presentation.Geometry.stagingPlatformSize,
		cframe = CFrame.new(Config.Support.StagingCenter + Vector3.new(0, -1, 0)),
		color = Presentation.Colors.stagingPlatform,
		material = Presentation.Materials.stagingPlatform,
		metadata = {
			stableId = "STAGING-PLATFORM",
			spatialKind = "StagingPlatform",
			tags = { "WalkableSurface" },
		},
	})
	WorldParts.createPart(support, {
		name = "TransitionStaging",
		size = Presentation.Geometry.stagingSpawnSize,
		cframe = cylinderCFrame(Config.Support.StagingCenter + Vector3.new(0, 0.2, 0)),
		color = Presentation.Colors.stagingSpawn,
		material = Presentation.Materials.stagingSpawn,
		canCollide = false,
		canTouch = false,
		canQuery = false,
		metadata = {
			stableId = "TRANSITION-STAGING",
			spatialKind = "Staging",
			tags = { "TransitionStaging", "TeleportTarget", "ForbiddenTrapSurface" },
			attributes = { ForbiddenTrapSurface = true },
		},
	})
	WorldParts.createPart(support, {
		name = "KillPlane",
		size = Presentation.Geometry.killPlaneSize,
		cframe = CFrame.new(Config.Support.KillPlaneCenter),
		color = Presentation.Colors.killPlane,
		material = Presentation.Materials.killPlane,
		transparency = 0.45,
		canCollide = false,
		canQuery = false,
		metadata = {
			stableId = "KILL-PLANE",
			spatialKind = "KillPlane",
			tags = { "KillPlane" },
			attributes = { KillY = Config.Support.KillPlaneCenter.Y },
		},
	})
end

function ArenaWorldBuilder.build(root: Instance)
	local arena = WorldParts.createModel(root, "CombatArena", {
		stableId = "COMBAT-ARENA",
		spatialKind = "Arena",
		tags = { "CombatArena" },
		attributes = {
			Diameter = Config.Arena.Diameter,
			StartingSafeRadius = Config.Arena.SafeRadius,
			SpawnRadius = Config.Arena.SpawnRadius,
		},
	})
	WorldParts.createPart(arena, {
		name = "ArenaFloor",
		size = Vector3.new(1.5, Config.Arena.Diameter, Config.Arena.Diameter),
		cframe = cylinderCFrame(Config.Arena.Center + Vector3.new(0, -0.75, 0)),
		color = Config.Arena.FloorColor,
		material = Config.Arena.FloorMaterial,
		shape = Enum.PartType.Cylinder,
		metadata = {
			stableId = "ARENA-FLOOR",
			spatialKind = "ArenaFloor",
			tags = { "ArenaFloor", "WalkableSurface" },
			attributes = {
				Diameter = Config.Arena.Diameter,
				StartingSafeRadius = Config.Arena.SafeRadius,
			},
		},
	})
	buildArenaMarkers(arena)
	buildBoundary(arena)
	buildSupport(root)
end

return table.freeze(ArenaWorldBuilder)
