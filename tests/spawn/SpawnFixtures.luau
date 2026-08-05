--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Items = require(ReplicatedStorage.Shared.Config.Items)
local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ServerScriptService.World.WorldConfig)

type GlobalPhase = Types.GlobalPhase
type Harness = SpawnModel.Harness
type Snapshot = SpawnModel.Snapshot
type Socket = SpawnModel.Socket
type BoundaryRng = {
	useMaximum: boolean,
	nextUnit: (BoundaryRng) -> number,
	nextInteger: (BoundaryRng, number, number) -> number,
}

local Fixtures = {}

function Fixtures.expect(condition: boolean, message: string)
	if not condition then
		error("TODO8_EXPECTATION_FAILED:" .. message)
	end
end

function Fixtures.equal(actual: unknown, expected: unknown, message: string)
	if actual ~= expected then
		error(
			string.format(
				"TODO8_EQUAL_FAILED:%s expected=%s actual=%s",
				message,
				tostring(expected),
				tostring(actual)
			)
		)
	end
end

function Fixtures.roster(playerCount: number): { number }
	local userIds: { number } = {}
	for index = 1, playerCount do
		table.insert(userIds, 81000 + index)
	end
	return userIds
end

function Fixtures.authoredSockets(): { Socket }
	local sockets: { Socket } = {}
	for _, sector in WorldConfig.Sectors do
		local sectorFrame = CFrame.new(sector.Center)
			* CFrame.Angles(0, math.rad(sector.RotationDegrees), 0)
		for index, offset in WorldConfig.SocketOffsets do
			table.insert(sockets, {
				id = `SOCKET-{sector.ShortId}-{string.format("%02d", index)}`,
				sectorId = sector.Id,
				position = (sectorFrame * CFrame.new(offset + Vector3.new(0, 0.68, 0))).Position,
				authoredRisk = false,
			})
		end
	end
	return sockets
end

function Fixtures.gridSockets(count: number, center: Vector3, authoredRisk: boolean?): { Socket }
	local sockets: { Socket } = {}
	local sectors = { "NORTH", "EAST", "SOUTH", "WEST" }
	for index = 1, count do
		local column = (index - 1) % 9
		local row = math.floor((index - 1) / 9)
		table.insert(sockets, {
			id = string.format("GRID-%03d", index),
			sectorId = sectors[((index - 1) % #sectors) + 1],
			position = center + Vector3.new(column * 14, 0, row * 14),
			authoredRisk = authoredRisk == true,
		})
	end
	return sockets
end

function Fixtures.start(
	harness: Harness,
	playerCount: number,
	phase: GlobalPhase?,
	now: number?,
	roundId: number?
)
	local roster = Fixtures.roster(playerCount)
	local result = harness.applyRound({
		phase = phase or "Phase1Opening",
		roundId = roundId or 1,
		seed = nil,
		rosterUserIds = roster,
		activeRosterUserIds = roster,
	}, now or 0)
	Fixtures.expect(result.ok, "round starts")
end

function Fixtures.signature(snapshot: Snapshot): string
	local entries: { string } = {}
	for _, pickup in snapshot.pickups do
		table.insert(
			entries,
			string.format("%s@%s#%d", pickup.ingredientId, pickup.socketId, pickup.generation)
		)
	end
	return table.concat(entries, "|")
end

function Fixtures.assertUniqueOccupancy(snapshot: Snapshot)
	local sockets: { [string]: boolean } = {}
	local pickups: { [string]: boolean } = {}
	for _, pickup in snapshot.pickups do
		Fixtures.expect(not sockets[pickup.socketId], "duplicate socket:" .. pickup.socketId)
		Fixtures.expect(not pickups[pickup.id], "duplicate pickup:" .. pickup.id)
		sockets[pickup.socketId] = true
		pickups[pickup.id] = true
	end
	Fixtures.equal(#snapshot.pickups, snapshot.activeCount, "snapshot active count")
end

function Fixtures.assertTypeFloor(snapshot: Snapshot)
	local present: { [string]: number } = {}
	for _, pickup in snapshot.pickups do
		present[pickup.ingredientId] = (present[pickup.ingredientId] or 0) + 1
	end
	for _, ingredientId in Items.IngredientIds do
		Fixtures.expect((present[ingredientId] or 0) >= 1, "missing type:" .. ingredientId)
	end
	Fixtures.equal(#Items.IngredientIds, 10, "locked ingredient count")
end

function Fixtures.boundaryRngFactory(useMaximum: boolean): (number) -> SpawnModel.Rng
	return function(_seed: number): SpawnModel.Rng
		local function nextUnit(_self: BoundaryRng): number
			return if useMaximum then 1 else 0
		end
		local function nextInteger(_self: BoundaryRng, minimum: number, maximum: number): number
			return if useMaximum then maximum else minimum
		end
		local rng: BoundaryRng = {
			useMaximum = useMaximum,
			nextUnit = nextUnit,
			nextInteger = nextInteger,
		}
		return rng
	end
end

return table.freeze(Fixtures)
