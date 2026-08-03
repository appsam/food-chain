--!strict

local Config = require(script.Parent.WorldConfig)
local WorldParts = require(script.Parent.WorldParts)

local ArenaWorldBuilder = {}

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
		local corridorCenter = Config.Arena.Center + vector * 65 + Vector3.new(0, 0.12, 0)
		WorldParts.createPart(arena, {
			name = `Corridor{id}`,
			size = Vector3.new(6, 0.14, 50),
			cframe = CFrame.lookAt(corridorCenter, corridorCenter + vector),
			color = Config.Arena.CorridorColor,
			material = Enum.Material.Neon,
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
			size = Vector3.new(0.3, 9, 9),
			cframe = cylinderCFrame(spawnPosition + Vector3.new(0, 0.35, 0)),
			color = Color3.fromRGB(245, 238, 177),
			material = Enum.Material.Neon,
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
			size = Vector3.new(0.2, 5, 5),
			cframe = cylinderCFrame(projectionPosition + Vector3.new(0, 0.22, 0)),
			color = Color3.fromRGB(132, 237, 174),
			material = Enum.Material.Neon,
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
		local blockerPosition = Config.Arena.Center + blockerVector * 70 + Vector3.new(0, 5, 0)
		WorldParts.createPart(arena, {
			name = `SightBlocker{id}`,
			size = Vector3.new(14, 10, 3),
			cframe = CFrame.lookAt(blockerPosition, Config.Arena.Center + Vector3.new(0, 5, 0)),
			color = Color3.fromRGB(87, 94, 112),
			material = Enum.Material.Metal,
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
		local position = Config.Arena.Center + vector * 119 + Vector3.new(0, 2, 0)
		WorldParts.createPart(arena, {
			name = `Boundary{string.format("%02d", index)}`,
			size = Vector3.new(10, 4, 2),
			cframe = CFrame.lookAt(position, Config.Arena.Center + Vector3.new(0, 2, 0)),
			color = Config.Arena.BoundaryColor,
			material = Enum.Material.Neon,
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
		size = Vector3.new(90, 2, 64),
		cframe = CFrame.new(Config.Support.LobbyCenter + Vector3.new(0, -1, 0)),
		color = Color3.fromRGB(71, 89, 112),
		material = Enum.Material.Slate,
		metadata = {
			stableId = "LOBBY-PLATFORM",
			spatialKind = "LobbyPlatform",
			tags = { "WalkableSurface" },
		},
	})
	WorldParts.createPart(support, {
		name = "LobbySpawn",
		size = Vector3.new(0.25, 12, 12),
		cframe = cylinderCFrame(Config.Support.LobbyCenter + Vector3.new(0, 0.2, 0)),
		color = Color3.fromRGB(119, 192, 255),
		material = Enum.Material.Neon,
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
		size = Vector3.new(70, 2, 44),
		cframe = CFrame.new(Config.Support.StagingCenter + Vector3.new(0, -1, 0)),
		color = Color3.fromRGB(102, 83, 127),
		material = Enum.Material.Metal,
		metadata = {
			stableId = "STAGING-PLATFORM",
			spatialKind = "StagingPlatform",
			tags = { "WalkableSurface" },
		},
	})
	WorldParts.createPart(support, {
		name = "TransitionStaging",
		size = Vector3.new(0.25, 12, 12),
		cframe = cylinderCFrame(Config.Support.StagingCenter + Vector3.new(0, 0.2, 0)),
		color = Color3.fromRGB(207, 149, 255),
		material = Enum.Material.Neon,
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
		size = Vector3.new(1200, 4, 900),
		cframe = CFrame.new(Config.Support.KillPlaneCenter),
		color = Color3.fromRGB(92, 24, 31),
		material = Enum.Material.SmoothPlastic,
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
		material = Enum.Material.Concrete,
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
