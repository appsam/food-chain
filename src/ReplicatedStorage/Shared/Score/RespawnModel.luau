--!strict

local Combat = require(script.Parent.Parent.Config.Combat)

export type Anchor = { id: string, direction: Vector3, lastUsedTick: number, walkable: boolean }
export type Enemy = { userId: number, position: Vector3 }
export type Request = { userId: number, dueTick: number, deathAcceptedTick: number }
export type Evaluation = {
	id: string,
	position: Vector3,
	lastUsedTick: number,
	minimumDistance: number,
	losEnemies: number,
	normal: boolean,
}
export type Allocation = Evaluation & { userId: number, protectionTicks: number }
export type LineOfSight = (Vector3, Vector3) -> boolean

local RespawnModel = {}
-- Authored radial directions are symmetric but their Vector3 projections are not bit-identical.
-- A millistud tie band preserves the authored ID tie-break instead of platform float noise.
local EPSILON = 0.001

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

function RespawnModel.projectRadius(safeRadius: number): number
	assert(finite(safeRadius) and safeRadius >= Combat.Arena.FinalSafeRadius, "SAFE_RADIUS_INVALID")
	return math.min(Combat.Arena.SpawnAnchorRadius, safeRadius - 8)
end

function RespawnModel.safeRadius(phaseTwoTick: number): number
	assert(finite(phaseTwoTick) and phaseTwoTick >= 0, "PHASE2_TICK_INVALID")
	if phaseTwoTick <= 3600 then
		return Combat.Arena.Radius
	end
	if phaseTwoTick >= 9000 then
		return Combat.Arena.FinalSafeRadius
	end
	local progress = (phaseTwoTick - 3600) / 5400
	return Combat.Arena.Radius + (Combat.Arena.FinalSafeRadius - Combat.Arena.Radius) * progress
end

local function evaluate(
	anchor: Anchor,
	radius: number,
	enemies: { Enemy },
	lineOfSight: LineOfSight
): Evaluation
	local position = anchor.direction.Unit * radius
	local minimumDistance = math.huge
	local losEnemies = 0
	local occupied = false
	for _, enemy in enemies do
		local distance = (enemy.position - position).Magnitude
		minimumDistance = math.min(minimumDistance, distance)
		if distance < Combat.Spawn.CharacterClearance then
			occupied = true
		end
		if
			distance <= Combat.Spawn.LineOfSightDistance and lineOfSight(position, enemy.position)
		then
			losEnemies += 1
		end
	end
	return {
		id = anchor.id,
		position = position,
		lastUsedTick = anchor.lastUsedTick,
		minimumDistance = minimumDistance,
		losEnemies = losEnemies,
		normal = anchor.walkable
			and not occupied
			and minimumDistance >= Combat.Spawn.EnemyDistance
			and losEnemies == 0,
	}
end

local function ordered(left: Evaluation, right: Evaluation, fallback: boolean): boolean
	if fallback and left.losEnemies ~= right.losEnemies then
		return left.losEnemies < right.losEnemies
	end
	if math.abs(left.minimumDistance - right.minimumDistance) > EPSILON then
		return left.minimumDistance > right.minimumDistance
	end
	if left.lastUsedTick ~= right.lastUsedTick then
		return left.lastUsedTick < right.lastUsedTick
	end
	return left.id < right.id
end

function RespawnModel.selectEvaluation(evaluations: { Evaluation }): (Evaluation, boolean)
	local normal: { Evaluation } = {}
	for _, candidate in evaluations do
		if candidate.normal then
			table.insert(normal, candidate)
		end
	end
	local fallback = #normal == 0
	local candidates = if fallback then table.clone(evaluations) else normal
	table.sort(candidates, function(left, right)
		return ordered(left, right, fallback)
	end)
	local selected = candidates[1]
	assert(selected ~= nil, "RESPAWN_ANCHOR_UNAVAILABLE")
	return selected, fallback
end

local function allocate(
	requests: { Request },
	anchors: { Anchor },
	safeRadius: number,
	liveEnemies: { Enemy },
	lineOfSight: LineOfSight,
	allocationTick: number
): { Allocation }
	local enemies = table.clone(liveEnemies)
	local allocations: { Allocation } = {}
	local radius = RespawnModel.projectRadius(safeRadius)
	for _, anchor in anchors do
		assert(anchor.walkable, `ARENA_RESPAWN_CORRIDOR_INVALID:{anchor.id}`)
	end
	for _, request in requests do
		local evaluations: { Evaluation } = {}
		for _, anchor in anchors do
			table.insert(evaluations, evaluate(anchor, radius, enemies, lineOfSight))
		end
		local selected, fallback = RespawnModel.selectEvaluation(evaluations)
		local allocation: Allocation = {
			userId = request.userId,
			id = selected.id,
			position = selected.position,
			lastUsedTick = selected.lastUsedTick,
			minimumDistance = selected.minimumDistance,
			losEnemies = selected.losEnemies,
			normal = selected.normal,
			protectionTicks = if fallback
				then Combat.Spawn.FallbackProtectionTicks
				else Combat.Spawn.ProtectionTicks,
		}
		table.insert(allocations, allocation)
		table.insert(enemies, { userId = request.userId, position = selected.position })
		for _, anchor in anchors do
			if anchor.id == selected.id then
				anchor.lastUsedTick = allocationTick
				break
			end
		end
	end
	return allocations
end

local function hash(seed: number, userId: number): number
	local value = (seed * 1103515245 + userId * 2654435761 + 12345) % 2147483647
	return value
end

function RespawnModel.allocateInitialBatch(
	userIds: { number },
	seed: number,
	anchors: { Anchor },
	safeRadius: number,
	lineOfSight: LineOfSight,
	allocationTick: number
): { Allocation }
	local orderedUsers = table.clone(userIds)
	table.sort(orderedUsers, function(left, right)
		local leftHash = hash(seed, left)
		local rightHash = hash(seed, right)
		return if leftHash == rightHash then left < right else leftHash < rightHash
	end)
	local requests: { Request } = {}
	for _, userId in orderedUsers do
		table.insert(requests, { userId = userId, dueTick = allocationTick, deathAcceptedTick = 0 })
	end
	return allocate(requests, anchors, safeRadius, {}, lineOfSight, allocationTick)
end

function RespawnModel.allocateRespawnBatch(
	requests: { Request },
	anchors: { Anchor },
	safeRadius: number,
	liveEnemies: { Enemy },
	lineOfSight: LineOfSight,
	allocationTick: number
): { Allocation }
	local orderedRequests = table.clone(requests)
	table.sort(orderedRequests, function(left, right)
		if left.dueTick ~= right.dueTick then
			return left.dueTick < right.dueTick
		end
		if left.deathAcceptedTick ~= right.deathAcceptedTick then
			return left.deathAcceptedTick < right.deathAcceptedTick
		end
		return left.userId < right.userId
	end)
	return allocate(orderedRequests, anchors, safeRadius, liveEnemies, lineOfSight, allocationTick)
end

return table.freeze(RespawnModel)
