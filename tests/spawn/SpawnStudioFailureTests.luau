--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local SpawnService = require(ServerScriptService.Services.SpawnService)
local Fixtures = require(script.Parent.SpawnFixtures)
local Support = require(script.Parent.SpawnStudioSupport)

local tests = {
	{
		name = "studio-six-client-exhausted-socket-failure",
		class = "failure",
		run = function(seed: number): unknown
			local players = Support.awaitSixClients()
			local roster: { number } = {}
			local ringPositions: { Vector3 } = {}
			for index, player in players do
				local angle = (index - 1) * math.pi * 2 / #players
				local position = Vector3.new(math.cos(angle) * 25, 4, math.sin(angle) * 25)
				Support.movePlayer(player, position)
				table.insert(roster, player.UserId)
				table.insert(ringPositions, position)
			end
			local sockets: { SpawnModel.Socket } = {}
			for index = 1, 26 do
				local playerIndex = ((index - 1) % #ringPositions) + 1
				table.insert(sockets, {
					id = string.format("EXHAUSTED-%02d", index),
					sectorId = ({ "NORTH", "EAST", "SOUTH", "WEST" })[((index - 1) % 4) + 1],
					position = ringPositions[playerIndex],
					authoredRisk = false,
				})
			end
			local receipts = 0
			local harness = SpawnService.newHarness({
				seed = seed,
				sockets = sockets,
				altarPosition = Vector3.new(0, 4, 0),
				onGrant = function()
					receipts += 1
				end,
			})
			local positions: { SpawnModel.PlayerPosition } = {}
			for index, userId in roster do
				table.insert(positions, { userId = userId, position = ringPositions[index] })
			end
			harness.setPlayers(positions)
			local startedAt = os.clock()
			Fixtures.expect(
				harness.applyRound({
					phase = "Phase1Opening",
					roundId = 91,
					seed = seed,
					rosterUserIds = roster,
					activeRosterUserIds = roster,
				}, 0).ok,
				"Studio failure round"
			)
			local boundedSeconds = os.clock() - startedAt
			Fixtures.expect(boundedSeconds < 1, "Studio exhausted selection bounded")
			Fixtures.equal(harness.snapshot().activeCount, 0, "Studio no invalid placement")
			Fixtures.equal(harness.diagnostics().exhaustedSelections, 1, "Studio bounded retry")

			harness.setPlayers({})
			Fixtures.expect(harness.step(0.1).ok, "Studio exhausted recovery")
			local recoveredActive = harness.snapshot().activeCount
			Fixtures.equal(recoveredActive, 26, "Studio clean recovery")
			Fixtures.assertUniqueOccupancy(harness.snapshot())
			Fixtures.assertTypeFloor(harness.snapshot())
			local pickup = harness.snapshot().pickups[1]
			local claim =
				harness.claim(roster[1], pickup.id, pickup.generation, pickup.position, 0.2)
			Fixtures.expect(claim.ok, "Studio recovered claim")
			local replay =
				harness.claim(roster[1], pickup.id, pickup.generation, pickup.position, 0.2)
			Fixtures.equal(replay.ok, false, "Studio recovered replay")
			Fixtures.equal(receipts, 1, "Studio no duplicate receipt")
			local replacementAt = claim.replacementAt
				or error("TODO8_STUDIO_FAILURE_REPLACEMENT_TIME_MISSING")
			harness.setPlayers({ { userId = roster[1], position = pickup.position } })
			Fixtures.expect(harness.step(replacementAt).ok, "Studio due replacement bounded")
			local blockedReplacement = harness.snapshot()
			Fixtures.equal(blockedReplacement.activeCount, 25, "Studio due deficit retained")
			Fixtures.equal(
				blockedReplacement.pendingReplacementCount,
				1,
				"Studio due replacement remains pending"
			)
			Fixtures.equal(
				blockedReplacement.pendingReplacementReason,
				"NO_ELIGIBLE_SOCKET",
				"Studio due retry reason"
			)
			harness.setPlayers({})
			Fixtures.expect(harness.step(replacementAt + 1).ok, "Studio due replacement recovers")
			Fixtures.equal(harness.snapshot().activeCount, 26, "Studio due recovery target")
			Fixtures.equal(
				harness.snapshot().pendingReplacementCount,
				0,
				"Studio due retry consumed"
			)
			Fixtures.assertUniqueOccupancy(harness.snapshot())
			Fixtures.equal(#Support.projectErrors(), 0, "Studio failure zero project errors")
			return {
				runtime = "authenticated Roblox Studio multiplayer",
				serverPlayers = #players,
				clientHandshakes = Support.readyCount(),
				clusterRadiusStuds = 25,
				clusteredClients = #players,
				exhaustedSockets = #sockets,
				boundedSeconds = boundedSeconds,
				boundedRetryCount = harness.diagnostics().replacementRetries,
				dueBlockedActive = blockedReplacement.activeCount,
				dueBlockedPending = blockedReplacement.pendingReplacementCount,
				dueRecoveredActive = harness.snapshot().activeCount,
				invalidPlacements = 0,
				recoveredActive = recoveredActive,
				duplicatePickups = 0,
				duplicateClaimSuccesses = 0,
				claimReceipts = receipts,
				hung = false,
				projectErrors = 0,
			}
		end,
	},
}

return table.freeze(tests)
