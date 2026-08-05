--!strict

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Items = require(ReplicatedStorage.Shared.Config.Items)
local SpawnService = require(ServerScriptService.Services.SpawnService)
local RoundService = require(ServerScriptService.Services.RoundService)
local Fixtures = require(script.Parent.SpawnFixtures)
local Support = require(script.Parent.SpawnStudioSupport)

local DURATIONS = {
	Intermission = 0.25,
	Phase1Opening = 3,
	Phase1Main = 0.25,
	Phase1Frenzy = 4,
	Transition = 2,
	Phase2 = 0.25,
	Results = 0.25,
}

local function activeParts(): { Part }
	local parts: { Part } = {}
	for _, instance in CollectionService:GetTagged(Items.Spawn.PickupTag) do
		if
			instance:IsA("Part")
			and instance.Parent ~= nil
			and instance:GetAttribute("SpawnState") == "Active"
		then
			table.insert(parts, instance)
		end
	end
	return parts
end

local tests = {
	{
		name = "studio-six-client-supply-happy",
		class = "happy",
		run = function(seed: number): unknown
			local players = Support.awaitSixClients()
			RoundService.stop()
			local disconnectClaim = nil
			local ok, result = pcall(function(): unknown
				local round =
					RoundService.startForStudioTests({ seed = seed, durations = DURATIONS })
				Support.waitUntil("six-player opening", 10, function(): boolean
					return round.snapshot().phase == "Phase1Opening"
						and #round.snapshot().rosterUserIds == 6
				end)
				Support.waitUntil("initial supply", 10, function(): boolean
					return ReplicatedStorage:GetAttribute("FoodChainActivePickupCount") == 26
						and #activeParts() == 26
				end)
				local model = SpawnService.getActiveHarnessForStudioTests()
				if model == nil then
					error("TODO8_ACTIVE_SPAWN_HARNESS_MISSING")
				end
				local initial = model.snapshot()
				Fixtures.equal(initial.target, 26, "six-player initial target")
				Fixtures.equal(initial.activeCount, 26, "six-player initial supply")
				Fixtures.assertTypeFloor(initial)
				Fixtures.assertUniqueOccupancy(initial)
				local parts = activeParts()
				local occupied: { [string]: boolean } = {}
				for _, part in parts do
					Fixtures.expect(part.Anchored, "pickup anchored")
					Fixtures.equal(
						part:GetAttribute("OwnedBy"),
						"FoodChainSpawnService",
						"server owner"
					)
					local socketId = part:GetAttribute("SocketId")
					Fixtures.expect(
						type(socketId) == "string" and not occupied[socketId],
						"world occupancy"
					)
					if type(socketId) == "string" then
						occupied[socketId] = true
					end
				end

				local claimCallbacks = 0
				local immutableClaim = false
				disconnectClaim = SpawnService.observeClaims(function(grant, receipt)
					claimCallbacks += 1
					immutableClaim = table.isfrozen(grant)
						and table.isfrozen(receipt)
						and receipt.grant == grant
				end)
				local selected = initial.pickups[1]
				for _, pickup in initial.pickups do
					if initial.typeCounts[pickup.ingredientId] > 1 then
						selected = pickup
						break
					end
				end
				Support.movePlayer(players[1], selected.position + Vector3.new(0, 2, 0))
				task.wait(0.1)
				local claim =
					SpawnService.claimForStudioTests(players[1], selected.id, selected.generation)
				Fixtures.expect(claim.ok, "real server claim")
				local replay =
					SpawnService.claimForStudioTests(players[1], selected.id, selected.generation)
				Fixtures.equal(replay.ok, false, "real replay rejected")
				Fixtures.equal(replay.reason, "CLAIM_PICKUP_NOT_ACTIVE", "real replay reason")
				Fixtures.equal(claimCallbacks, 1, "real single claim callback")
				Fixtures.expect(immutableClaim, "real immutable claim boundary")
				local cooldownTicks = claim.cooldownTicks or error("TODO8_STUDIO_COOLDOWN_MISSING")
				Fixtures.expect(
					cooldownTicks >= Items.Spawn.NormalRespawnMinTicks
						and cooldownTicks <= Items.Spawn.NormalRespawnMaxTicks,
					"real normal cooldown range"
				)

				local afterClaim = model.snapshot()
				local minimumSector = math.huge
				local leastSectors: { [string]: boolean } = {}
				for sectorId, count in afterClaim.sectorCounts do
					if count < minimumSector then
						minimumSector = count
						table.clear(leastSectors)
						leastSectors[sectorId] = true
					elseif count == minimumSector then
						leastSectors[sectorId] = true
					end
				end
				local idsAfterClaim: { [string]: boolean } = {}
				for _, pickup in afterClaim.pickups do
					idsAfterClaim[pickup.id] = true
				end
				Fixtures.expect(
					SpawnService.advanceForStudioTests(cooldownTicks / 60 + 0.05).ok,
					"real replacement advance"
				)
				local replacement = nil
				for _, pickup in model.snapshot().pickups do
					if not idsAfterClaim[pickup.id] then
						replacement = pickup
						break
					end
				end
				Fixtures.expect(replacement ~= nil, "real replacement exists")
				if replacement == nil then
					error("TODO8_STUDIO_REPLACEMENT_UNREACHABLE")
				end
				Fixtures.expect(leastSectors[replacement.sectorId] == true, "real least sector")
				Fixtures.expect(
					replacement.socketId ~= selected.socketId,
					"real fixed point avoided"
				)

				local beforeRelocation = model.snapshot()
				Fixtures.expect(
					SpawnService.advanceForStudioTests(35.05).ok,
					"real relocation advance"
				)
				local moved = 0
				local oldById = {}
				for _, pickup in beforeRelocation.pickups do
					oldById[pickup.id] = pickup
				end
				for _, pickup in model.snapshot().pickups do
					local old = oldById[pickup.id]
					if old ~= nil and pickup.generation > old.generation then
						Fixtures.expect(pickup.socketId ~= old.socketId, "real relocation socket")
						moved += 1
					end
				end
				Fixtures.expect(moved > 0, "real untouched pickup relocation")

				Fixtures.expect(
					SpawnService.setSelectedRecipe(players[1], "Predator").ok,
					"real recipe selection"
				)
				local compass = SpawnService.requestCompassForStudioTests(players[1])
				Fixtures.expect(compass.ok and compass.ping ~= nil, "real normal compass")
				if compass.ping == nil then
					error("TODO8_STUDIO_COMPASS_UNREACHABLE")
				end
				Fixtures.expect(
					compass.ping.ingredientId == "Claw" or compass.ping.ingredientId == "Fang",
					"real compass required filter"
				)
				Fixtures.equal(
					SpawnService.requestCompassForStudioTests(players[1]).reason,
					"COMPASS_THROTTLED",
					"real normal compass throttle"
				)
				Fixtures.expect(
					SpawnService.advanceForStudioTests(20.05).ok,
					"normal compass interval"
				)
				Fixtures.expect(
					SpawnService.requestCompassForStudioTests(players[1]).ok,
					"normal compass release"
				)

				Support.waitUntil("frenzy", 10, function(): boolean
					return round.snapshot().phase == "Phase1Frenzy"
				end)
				local frenzySnapshot = model.snapshot()
				local frenzyPickup = frenzySnapshot.pickups[1]
				for _, pickup in frenzySnapshot.pickups do
					if frenzySnapshot.typeCounts[pickup.ingredientId] > 1 then
						frenzyPickup = pickup
						break
					end
				end
				Support.movePlayer(players[1], frenzyPickup.position + Vector3.new(0, 2, 0))
				task.wait(0.1)
				local frenzyClaim = SpawnService.claimForStudioTests(
					players[1],
					frenzyPickup.id,
					frenzyPickup.generation
				)
				Fixtures.expect(frenzyClaim.ok, "real frenzy claim")
				local frenzyTicks = frenzyClaim.cooldownTicks
					or error("TODO8_FRENZY_COOLDOWN_MISSING")
				Fixtures.expect(
					frenzyTicks >= Items.Spawn.FrenzyRespawnMinTicks
						and frenzyTicks <= Items.Spawn.FrenzyRespawnMaxTicks,
					"real frenzy cooldown range"
				)
				Fixtures.equal(
					SpawnService.requestCompassForStudioTests(players[1]).reason,
					"COMPASS_THROTTLED",
					"real frenzy compass throttle"
				)
				Fixtures.expect(
					SpawnService.advanceForStudioTests(10.05).ok,
					"frenzy compass interval"
				)
				Fixtures.expect(
					SpawnService.requestCompassForStudioTests(players[1]).ok,
					"frenzy compass release"
				)
				Fixtures.assertTypeFloor(model.snapshot())

				Support.waitUntil("transition cleanup", 10, function(): boolean
					return round.snapshot().phase == "Transition"
						and ReplicatedStorage:GetAttribute("FoodChainActivePickupCount") == 0
						and #activeParts() == 0
				end)
				local transitionClaim = SpawnService.claimForStudioTests(
					players[1],
					frenzyPickup.id,
					frenzyPickup.generation
				)
				Fixtures.equal(
					transitionClaim.reason,
					"CLAIM_PHASE_LOCKED",
					"real transition claim lock"
				)
				Fixtures.equal(#Support.projectErrors(), 0, "zero project errors")
				return {
					runtime = "authenticated Roblox Studio multiplayer",
					serverPlayers = #players,
					clientHandshakes = Support.readyCount(),
					lockedRoster = #round.snapshot().rosterUserIds,
					initialTarget = initial.target,
					initialActive = initial.activeCount,
					ingredientTypes = 10,
					anchoredServerOwned = #parts,
					claimSuccesses = 2,
					duplicateClaimSuccesses = 0,
					claimReceipts = claimCallbacks,
					normalCooldownTicks = cooldownTicks,
					frenzyCooldownTicks = frenzyTicks,
					replacementSector = replacement.sectorId,
					relocatedPickups = moved,
					compassNormalThrottleSeconds = 20,
					compassFrenzyThrottleSeconds = 10,
					transitionActive = 0,
					projectErrors = 0,
				}
			end)
			if disconnectClaim ~= nil then
				disconnectClaim()
			end
			RoundService.stop()
			if not ok then
				error(tostring(result))
			end
			return result
		end,
	},
}

return table.freeze(tests)
