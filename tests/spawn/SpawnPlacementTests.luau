--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Items = require(ReplicatedStorage.Shared.Config.Items)
local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local Fixtures = require(script.Parent.SpawnFixtures)

type Socket = SpawnModel.Socket

local function make(seed: number, sockets: { Socket }, useMaximum: boolean?)
	return SpawnModel.new({
		seed = seed,
		sockets = sockets,
		altarPosition = Vector3.zero,
		rngFactory = if useMaximum == nil then nil else Fixtures.boundaryRngFactory(useMaximum),
	})
end

local function activeFor(socket: Socket, playerPosition: Vector3?): number
	local harness = make(81001, { socket })
	if playerPosition ~= nil then
		harness.setPlayers({
			{
				userId = Fixtures.roster(1)[1],
				position = playerPosition,
			},
		})
	end
	Fixtures.start(harness, 1)
	return harness.snapshot().activeCount
end

local tests = {
	{
		name = "target-type-bag-sector-and-capacity-matrix",
		class = "happy",
		run = function(seed: number): unknown
			local sockets = Fixtures.authoredSockets()
			Fixtures.equal(#sockets, 72, "authored socket capacity")
			local expected = { [1] = 26, [6] = 26, [8] = 32, [12] = 44 }
			local targets: { [string]: number } = {}
			for _, playerCount in { 1, 6, 8, 12 } do
				local harness = make(seed, sockets)
				Fixtures.start(harness, playerCount)
				local snapshot = harness.snapshot()
				Fixtures.equal(snapshot.target, expected[playerCount], "target matrix")
				Fixtures.equal(snapshot.activeCount, expected[playerCount], "active matrix")
				Fixtures.assertUniqueOccupancy(snapshot)
				Fixtures.assertTypeFloor(snapshot)
				local minimumType = math.huge
				local maximumType = 0
				for _, count in snapshot.typeCounts do
					minimumType = math.min(minimumType, count)
					maximumType = math.max(maximumType, count)
				end
				Fixtures.expect(maximumType - minimumType <= 1, "shuffled bag equal rarity")
				local minimumSector = math.huge
				local maximumSector = 0
				for _, count in snapshot.sectorCounts do
					minimumSector = math.min(minimumSector, count)
					maximumSector = math.max(maximumSector, count)
				end
				Fixtures.expect(maximumSector - minimumSector <= 1, "least-sector balance")
				targets[tostring(playerCount)] = snapshot.target
			end

			local first = make(seed, sockets)
			local repeated = make(seed, sockets)
			local different = make(seed + 1, sockets)
			Fixtures.start(first, 8)
			Fixtures.start(repeated, 8)
			Fixtures.start(different, 8)
			local signature = Fixtures.signature(first.snapshot())
			Fixtures.equal(signature, Fixtures.signature(repeated.snapshot()), "same seed")
			Fixtures.expect(signature ~= Fixtures.signature(different.snapshot()), "different seed")

			local bounded = make(seed, Fixtures.gridSockets(20, Vector3.new(100, 0, 0)))
			Fixtures.start(bounded, 12)
			Fixtures.equal(bounded.snapshot().target, 20, "capacity-bound target")
			Fixtures.equal(bounded.snapshot().activeCount, 20, "capacity-bound supply")
			Fixtures.assertTypeFloor(bounded.snapshot())
			return {
				targets = targets,
				authoredCapacity = #sockets,
				p12ApprovedTarget = 44,
				boundedCapacityProbe = 20,
				typeCount = #Items.IngredientIds,
				deterministic = true,
			}
		end,
	},
	{
		name = "clearance-risk-and-least-sector-boundaries",
		class = "happy",
		run = function(seed: number): unknown
			local function socket(id: string, position: Vector3, authoredRisk: boolean): Socket
				return {
					id = id,
					sectorId = "NORTH",
					position = position,
					authoredRisk = authoredRisk,
				}
			end
			Fixtures.equal(
				activeFor(socket("A", Vector3.new(24.999, 0, 0), false), nil),
				0,
				"altar below 25"
			)
			Fixtures.equal(
				activeFor(socket("B", Vector3.new(25, 0, 0), false), nil),
				1,
				"altar at 25"
			)
			Fixtures.equal(
				activeFor(socket("C", Vector3.new(100, 0, 0), false), Vector3.new(111.999, 0, 0)),
				0,
				"player below 12"
			)
			Fixtures.equal(
				activeFor(socket("D", Vector3.new(100, 0, 0), false), Vector3.new(112, 0, 0)),
				1,
				"player at 12"
			)
			Fixtures.equal(
				activeFor(socket("RISK", Vector3.zero, true), Vector3.zero),
				1,
				"authored risk exception"
			)

			local harness = make(seed, Fixtures.authoredSockets())
			Fixtures.start(harness, 6)
			local before = harness.snapshot()
			local selected = before.pickups[1]
			for _, pickup in before.pickups do
				if before.typeCounts[pickup.ingredientId] > 1 then
					selected = pickup
					break
				end
			end
			local claim = harness.claim(
				Fixtures.roster(6)[1],
				selected.id,
				selected.generation,
				selected.position,
				1
			)
			Fixtures.expect(claim.ok, "replacement source claim")
			local afterClaim = harness.snapshot()
			local minimum = math.huge
			local least: { [string]: boolean } = {}
			for sectorId, count in afterClaim.sectorCounts do
				if count < minimum then
					minimum = count
					table.clear(least)
					least[sectorId] = true
				elseif count == minimum then
					least[sectorId] = true
				end
			end
			local priorIds: { [string]: boolean } = {}
			for _, pickup in afterClaim.pickups do
				priorIds[pickup.id] = true
			end
			local dueAt = claim.replacementAt or error("TODO8_REPLACEMENT_TIME_MISSING")
			Fixtures.expect(harness.step(dueAt).ok, "replacement due")
			local replacement = nil
			for _, pickup in harness.snapshot().pickups do
				if not priorIds[pickup.id] then
					replacement = pickup
					break
				end
			end
			Fixtures.expect(replacement ~= nil, "replacement created")
			if replacement == nil then
				error("TODO8_REPLACEMENT_UNREACHABLE")
			end
			Fixtures.expect(least[replacement.sectorId] == true, "least sector selected")
			Fixtures.expect(replacement.socketId ~= selected.socketId, "fixed point avoided")
			Fixtures.assertUniqueOccupancy(harness.snapshot())
			return {
				altarBoundary = { blocked = 24.999, allowed = 25 },
				playerBoundary = { blocked = 11.999, allowed = 12 },
				authoredRiskBypass = true,
				leastSector = replacement.sectorId,
				fixedPointRepeated = false,
			}
		end,
	},
	{
		name = "normal-and-frenzy-cooldown-boundaries",
		class = "happy",
		run = function(_seed: number): unknown
			local oneSocket = Fixtures.gridSockets(1, Vector3.new(100, 0, 0))
			local function cooldownTicks(
				phase: "Phase1Opening" | "Phase1Frenzy",
				maximum: boolean
			): number
				local harness = make(81003, oneSocket, maximum)
				Fixtures.start(harness, 1, phase)
				local pickup = harness.snapshot().pickups[1]
				local claim = harness.claim(
					Fixtures.roster(1)[1],
					pickup.id,
					pickup.generation,
					pickup.position,
					1
				)
				Fixtures.expect(claim.ok, "boundary claim")
				return claim.cooldownTicks or error("TODO8_COOLDOWN_MISSING")
			end
			local normalMin = cooldownTicks("Phase1Opening", false)
			local normalMax = cooldownTicks("Phase1Opening", true)
			local frenzyMin = cooldownTicks("Phase1Frenzy", false)
			local frenzyMax = cooldownTicks("Phase1Frenzy", true)
			Fixtures.equal(normalMin, Items.Spawn.NormalRespawnMinTicks, "normal minimum")
			Fixtures.equal(normalMax, Items.Spawn.NormalRespawnMaxTicks, "normal maximum")
			Fixtures.equal(frenzyMin, Items.Spawn.FrenzyRespawnMinTicks, "frenzy minimum")
			Fixtures.equal(frenzyMax, Items.Spawn.FrenzyRespawnMaxTicks, "frenzy maximum")
			return {
				normalTicks = { minimum = normalMin, maximum = normalMax },
				frenzyTicks = { minimum = frenzyMin, maximum = frenzyMax },
			}
		end,
	},
}

return table.freeze(tests)
