--!strict

local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.WorldConfig)

export type Report = { corridorSamples: number, projectedLegal: number, errors: { string } }

local ArenaValidator = {}

local function kindParts(root: Instance, kind: string): { BasePart }
	local matches: { BasePart } = {}
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant:GetAttribute("SpatialKind") == kind then
			table.insert(matches, descendant)
		end
	end
	return matches
end

local function direction(index: number): Vector3
	local angle = math.rad((index - 1) * 30)
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

local function directionId(index: number): string
	return `A{string.format("%02d", index)}`
end

local function radiusFromCenter(position: Vector3): number
	local offset = position - Config.Arena.Center
	return Vector2.new(offset.X, offset.Z).Magnitude
end

local function blockerContains(blocker: BasePart, position: Vector3): boolean
	local localPoint =
		blocker.CFrame:PointToObjectSpace(Vector3.new(position.X, blocker.Position.Y, position.Z))
	return math.abs(localPoint.X) <= blocker.Size.X / 2 + 2.5
		and math.abs(localPoint.Z) <= blocker.Size.Z / 2 + 2.5
end

local function mapByDirection(
	parts: { BasePart },
	errors: { string },
	kind: string
): { [string]: BasePart }
	local mapped: { [string]: BasePart } = {}
	for _, part in ipairs(parts) do
		local id = part:GetAttribute("DirectionId")
		if type(id) ~= "string" or id == "" then
			table.insert(errors, `{kind}_DIRECTION_ID_INVALID:{part.Name}`)
		elseif mapped[id] then
			table.insert(errors, `{kind}_DIRECTION_DUPLICATE:{id}`)
		else
			mapped[id] = part
		end
	end
	return mapped
end

local function floorWalkable(root: Instance, floor: BasePart, position: Vector3): boolean
	if not floor.CanCollide or radiusFromCenter(position) > Config.Arena.Diameter / 2 then
		return false
	end
	if not root:IsDescendantOf(Workspace) then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { floor }
	local result =
		Workspace:Raycast(position + Vector3.new(0, 20, 0), Vector3.new(0, -40, 0), params)
	return result ~= nil and result.Instance == floor and result.Normal.Y > 0.95
end

function ArenaValidator.validate(root: Instance): Report
	local errors: { string } = {}
	local floors = kindParts(root, "ArenaFloor")
	local spawns = kindParts(root, "ArenaSpawn")
	local corridors = kindParts(root, "ArenaCorridor")
	local projections = kindParts(root, "ArenaProjection")
	local blockers = kindParts(root, "LineOfSightBlocker")
	if #floors ~= 1 then
		table.insert(errors, `ARENA_FLOOR_COUNT:{#floors}`)
	end
	if #spawns ~= 12 then
		table.insert(errors, `ARENA_SPAWN_COUNT:{#spawns}`)
	end
	if #corridors ~= 12 then
		table.insert(errors, `ARENA_CORRIDOR_COUNT:{#corridors}`)
	end
	if #projections ~= 12 then
		table.insert(errors, `ARENA_PROJECTION_COUNT:{#projections}`)
	end
	if #blockers ~= 12 then
		table.insert(errors, `ARENA_LOS_BLOCKER_COUNT:{#blockers}`)
	end
	local floor = floors[1]
	if floor == nil then
		table.sort(errors)
		return { corridorSamples = 0, projectedLegal = 0, errors = errors }
	end
	if
		not floor:IsA("Part")
		or floor.Shape ~= Enum.PartType.Cylinder
		or math.abs(floor.Size.Y - Config.Arena.Diameter) > 0.01
		or math.abs(floor.Size.Z - Config.Arena.Diameter) > 0.01
		or floor:GetAttribute("Diameter") ~= 240
		or floor:GetAttribute("StartingSafeRadius") ~= 120
	then
		table.insert(errors, "ARENA_DIMENSIONS_LOCK_VIOLATION")
	end

	local spawnById = mapByDirection(spawns, errors, "ARENA_SPAWN")
	local corridorById = mapByDirection(corridors, errors, "ARENA_CORRIDOR")
	local projectionById = mapByDirection(projections, errors, "ARENA_PROJECTION")
	local corridorSamples = 0
	local projectedLegal = 0
	for index = 1, Config.Arena.DirectionCount do
		local id = directionId(index)
		local vector = direction(index)
		local spawn = spawnById[id]
		local corridor = corridorById[id]
		local projection = projectionById[id]
		if spawn == nil then
			table.insert(errors, `ARENA_SPAWN_MISSING:{id}`)
		else
			local expected = Config.Arena.Center + vector * Config.Arena.SpawnRadius
			local planarDelta =
				Vector2.new(spawn.Position.X - expected.X, spawn.Position.Z - expected.Z).Magnitude
			if
				planarDelta > 0.05
				or math.abs(radiusFromCenter(spawn.Position) - 90) > 0.05
				or spawn:GetAttribute("DirectionIndex") ~= index
				or spawn:GetAttribute("Radius") ~= 90
			then
				table.insert(errors, `ARENA_SPAWN_GEOMETRY_INVALID:{id}`)
			end
		end
		if
			corridor == nil
			or corridor:GetAttribute("MinimumRadius") ~= 40
			or corridor:GetAttribute("MaximumRadius") ~= 90
		then
			table.insert(errors, `ARENA_CORRIDOR_METADATA_INVALID:{id}`)
		end

		for radius = Config.Arena.CorridorMinimumRadius, Config.Arena.CorridorMaximumRadius do
			corridorSamples += 1
			local sample = Config.Arena.Center + vector * radius
			if not floorWalkable(root, floor, sample) then
				table.insert(errors, `ARENA_CORRIDOR_NOT_WALKABLE:{id}:radius={radius}`)
			end
			for _, blocker in ipairs(blockers) do
				if blocker.CanCollide and blockerContains(blocker, sample) then
					table.insert(
						errors,
						`ARENA_CORRIDOR_BLOCKED:{id}:radius={radius}:{tostring(
							blocker:GetAttribute("StableId")
						)}`
					)
				end
			end
		end

		if projection == nil then
			table.insert(errors, `ARENA_PROJECTION_MISSING:{id}`)
		else
			local expected = Config.Arena.Center + vector * 58
			local planarDelta = Vector2.new(
				projection.Position.X - expected.X,
				projection.Position.Z - expected.Z
			).Magnitude
			if
				planarDelta <= 0.05
				and math.abs(radiusFromCenter(projection.Position) - 58) <= 0.05
				and projection:GetAttribute("SafeRadius") == 66
				and projection:GetAttribute("Radius") == 58
				and floorWalkable(root, floor, expected)
			then
				projectedLegal += 1
			else
				table.insert(errors, `ARENA_PROJECTION_ILLEGAL:{id}`)
			end
		end
	end

	for _, blocker in ipairs(blockers) do
		if not blocker.CanCollide or blocker:GetAttribute("BlocksLineOfSight") ~= true then
			table.insert(
				errors,
				`ARENA_LOS_BLOCKER_INVALID:{tostring(blocker:GetAttribute("StableId"))}`
			)
		end
	end
	table.sort(errors)
	return { corridorSamples = corridorSamples, projectedLegal = projectedLegal, errors = errors }
end

return table.freeze(ArenaValidator)
