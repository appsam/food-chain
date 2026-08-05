--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local Fixtures = require(script.Parent.SpawnFixtures)

local tests = {
	{
		name = "relocation-generation-atomic-claim-and-round-cleanup",
		class = "happy",
		run = function(seed: number): unknown
			local grantCount = 0
			local immutableBoundary = false
			local harness = SpawnModel.new({
				seed = seed,
				sockets = Fixtures.authoredSockets(),
				altarPosition = Vector3.zero,
				onGrant = function(grant, receipt)
					grantCount += 1
					immutableBoundary = table.isfrozen(grant)
						and table.isfrozen(receipt)
						and receipt.grant == grant
				end,
			})
			Fixtures.start(harness, 6)
			local before = harness.snapshot()
			local watched = before.pickups[1]
			Fixtures.expect(harness.step(35).ok, "35 second relocation step")
			local after = harness.snapshot()
			local relocated = nil
			for _, pickup in after.pickups do
				if pickup.id == watched.id then
					relocated = pickup
					break
				end
			end
			Fixtures.expect(relocated ~= nil, "watched pickup remains active")
			if relocated == nil then
				error("TODO8_RELOCATION_UNREACHABLE")
			end
			Fixtures.equal(relocated.generation, watched.generation + 1, "relocation generation")
			Fixtures.expect(relocated.socketId ~= watched.socketId, "relocation changes socket")
			Fixtures.equal(
				harness.diagnostics().relocated,
				before.activeCount,
				"all due relocations"
			)
			Fixtures.assertUniqueOccupancy(after)
			Fixtures.assertTypeFloor(after)

			local stale = harness.claim(
				Fixtures.roster(6)[1],
				relocated.id,
				watched.generation,
				relocated.position,
				35
			)
			Fixtures.equal(stale.ok, false, "stale generation rejected")
			Fixtures.equal(stale.reason, "CLAIM_GENERATION_STALE", "stale reason")
			local success = harness.claim(
				Fixtures.roster(6)[1],
				relocated.id,
				relocated.generation,
				relocated.position,
				35.1
			)
			Fixtures.expect(success.ok, "current generation claim")
			local replay = harness.claim(
				Fixtures.roster(6)[1],
				relocated.id,
				relocated.generation,
				relocated.position,
				35.1
			)
			Fixtures.equal(replay.ok, false, "replay rejected")
			Fixtures.equal(replay.reason, "CLAIM_PICKUP_NOT_ACTIVE", "replay reason")
			Fixtures.equal(grantCount, 1, "single downstream grant")
			Fixtures.expect(immutableBoundary, "immutable grant receipt")
			Fixtures.equal(harness.snapshot().receiptCount, 1, "single receipt")

			local another = harness.snapshot().pickups[1]
			local late =
				harness.claim(999999, another.id, another.generation, another.position, 35.2)
			Fixtures.equal(late.reason, "CLAIM_PLAYER_NOT_ACTIVE_ROSTER", "late player")
			local roster = Fixtures.roster(6)
			Fixtures.expect(
				harness.applyRound({
					phase = "Transition",
					roundId = 1,
					seed = nil,
					rosterUserIds = roster,
					activeRosterUserIds = roster,
				}, 36).ok,
				"transition cleanup"
			)
			Fixtures.equal(harness.snapshot().activeCount, 0, "transition supply removed")
			local phaseLocked =
				harness.claim(roster[1], another.id, another.generation, another.position, 36)
			Fixtures.equal(phaseLocked.reason, "CLAIM_PHASE_LOCKED", "transition claim lock")
			Fixtures.expect(
				harness.applyRound({
					phase = "Phase1Opening",
					roundId = 2,
					seed = seed + 1,
					rosterUserIds = roster,
					activeRosterUserIds = roster,
				}, 37).ok,
				"next round starts"
			)
			Fixtures.expect(harness.step(60).ok, "past stale timer")
			Fixtures.equal(harness.snapshot().activeCount, 26, "next round target stable")
			Fixtures.equal(harness.snapshot().receiptCount, 0, "next round receipt counter reset")
			Fixtures.assertUniqueOccupancy(harness.snapshot())
			Fixtures.assertTypeFloor(harness.snapshot())
			Fixtures.expect(harness.diagnostics().staleTimers >= 1, "old timer invalidated")
			return {
				relocatedAtSeconds = 35,
				generationInvalidated = true,
				claimSuccesses = 1,
				downstreamReceipts = grantCount,
				replaySuccesses = 0,
				transitionActive = 0,
				staleTimers = harness.diagnostics().staleTimers,
				nextRoundActive = harness.snapshot().activeCount,
			}
		end,
	},
	{
		name = "absent-type-repair-and-bounded-no-alternative-relocation",
		class = "failure",
		run = function(seed: number): unknown
			local harness = SpawnModel.new({
				seed = seed,
				sockets = Fixtures.authoredSockets(),
				altarPosition = Vector3.zero,
			})
			Fixtures.start(harness, 6)
			local initial = harness.snapshot()
			local chosenType = initial.pickups[1].ingredientId
			for ingredientId, count in initial.typeCounts do
				if count < initial.typeCounts[chosenType] then
					chosenType = ingredientId
				end
			end
			local chosenPickups = {}
			for _, pickup in initial.pickups do
				if pickup.ingredientId == chosenType then
					table.insert(chosenPickups, pickup)
				end
			end
			for index, pickup in chosenPickups do
				local claim = harness.claim(
					Fixtures.roster(6)[1],
					pickup.id,
					pickup.generation,
					pickup.position,
					index
				)
				Fixtures.expect(claim.ok, "floor probe claim")
			end
			local repaired = harness.snapshot()
			Fixtures.equal(repaired.activeCount, repaired.target, "floor repair restores target")
			Fixtures.expect(repaired.typeCounts[chosenType] >= 1, "claimed-away type repaired")
			Fixtures.assertTypeFloor(repaired)

			local noAlternative = SpawnModel.new({
				seed = seed,
				sockets = Fixtures.gridSockets(1, Vector3.new(100, 0, 0)),
				altarPosition = Vector3.zero,
			})
			Fixtures.start(noAlternative, 1)
			local before = noAlternative.snapshot().pickups[1]
			local startedAt = os.clock()
			Fixtures.expect(noAlternative.step(35).ok, "bounded relocation step")
			local elapsed = os.clock() - startedAt
			local after = noAlternative.snapshot().pickups[1]
			Fixtures.expect(elapsed < 1, "no-alternative relocation bounded")
			Fixtures.equal(after.socketId, before.socketId, "no-alternative socket retained")
			Fixtures.equal(after.generation, before.generation, "no false generation")
			Fixtures.equal(
				noAlternative.diagnostics().relocationNoAlternative,
				1,
				"bounded no-alternative result"
			)
			return {
				repairedType = chosenType,
				repairedCount = repaired.typeCounts[chosenType],
				active = repaired.activeCount,
				noAlternativeSeconds = elapsed,
				boundedAttempts = noAlternative.diagnostics().relocationNoAlternative,
			}
		end,
	},
}

return table.freeze(tests)
