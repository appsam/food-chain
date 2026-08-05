--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local Fixtures = require(script.Parent.SpawnFixtures)

local tests = {
	{
		name = "due-replacement-survives-temporary-socket-exhaustion",
		class = "failure",
		run = function(seed: number): unknown
			local sockets = Fixtures.gridSockets(26, Vector3.new(100, 0, 0))
			local harness = SpawnModel.new({
				seed = seed,
				sockets = sockets,
				altarPosition = Vector3.zero,
			})
			Fixtures.start(harness, 6)
			local before = harness.snapshot()
			local selected = nil
			for _, pickup in before.pickups do
				if before.typeCounts[pickup.ingredientId] >= 2 then
					selected = pickup
					break
				end
			end
			Fixtures.expect(selected ~= nil, "fixture has a non-floor pickup")
			if selected == nil then
				error("TODO8_EXHAUSTION_FIXTURE_INVALID")
			end
			local roster = Fixtures.roster(6)
			local claimed =
				harness.claim(roster[1], selected.id, selected.generation, selected.position, 0)
			Fixtures.expect(
				claimed.ok and claimed.replacementAt ~= nil,
				"claim schedules replacement"
			)
			Fixtures.equal(harness.snapshot().activeCount, 25, "claim creates one deficit")

			harness.setPlayers({ { userId = roster[1], position = selected.position } })
			local dueAt = claimed.replacementAt :: number
			Fixtures.expect(harness.step(dueAt).ok, "due replacement is bounded while blocked")
			Fixtures.equal(
				harness.snapshot().activeCount,
				25,
				"blocked replacement stays deficient"
			)
			Fixtures.equal(
				harness.snapshot().pendingReplacementCount,
				1,
				"blocked due replacement remains pending"
			)

			harness.setPlayers({})
			Fixtures.expect(harness.step(dueAt + 1).ok, "eligibility change retries pending demand")
			Fixtures.equal(harness.snapshot().activeCount, 26, "supply recovers exactly once")
			Fixtures.equal(
				harness.snapshot().pendingReplacementCount,
				0,
				"recovered demand consumed"
			)
			Fixtures.assertUniqueOccupancy(harness.snapshot())
			return {
				before = before.activeCount,
				blocked = 25,
				recovered = harness.snapshot().activeCount,
				pending = harness.snapshot().pendingReplacementCount,
			}
		end,
	},
	{
		name = "multiple-exhausted-demands-retry-once-and-cancel-across-rounds",
		class = "failure",
		run = function(seed: number): unknown
			local roster = Fixtures.roster(6)
			local harness = SpawnModel.new({
				seed = seed,
				sockets = Fixtures.gridSockets(26, Vector3.new(100, 0, 0)),
				altarPosition = Vector3.zero,
				rngFactory = Fixtures.boundaryRngFactory(false),
			})
			Fixtures.start(harness, 6)
			local blockedPositions = {}
			for claimIndex = 1, 3 do
				local snapshot = harness.snapshot()
				local selected = nil
				for _, pickup in snapshot.pickups do
					if snapshot.typeCounts[pickup.ingredientId] > 1 then
						selected = pickup
						break
					end
				end
				Fixtures.expect(selected ~= nil, "simultaneous deficit pickup exists")
				if selected == nil then
					error("TODO8_MULTI_DEFICIT_FIXTURE_INVALID")
				end
				local claim = harness.claim(
					roster[claimIndex],
					selected.id,
					selected.generation,
					selected.position,
					claimIndex * 0.01
				)
				Fixtures.expect(claim.ok, "simultaneous deficit claim")
				table.insert(blockedPositions, {
					userId = roster[claimIndex],
					position = selected.position,
				})
			end
			Fixtures.equal(harness.snapshot().activeCount, 23, "three due deficits")
			harness.setPlayers(blockedPositions)
			Fixtures.expect(harness.step(10.03).ok, "three exhausted demands processed once")
			local blocked = harness.snapshot()
			Fixtures.equal(blocked.activeCount, 23, "exhausted multiple demand count")
			Fixtures.equal(blocked.pendingReplacementCount, 3, "three demands retained")
			Fixtures.equal(blocked.pendingDeficitCount, 3, "three deficits observable")
			Fixtures.equal(
				blocked.pendingReplacementReason,
				"NO_ELIGIBLE_SOCKET",
				"exhaustion reason observable"
			)
			Fixtures.equal(blocked.nextReplacementRetryAt, 11.03, "bounded retry time")
			Fixtures.equal(harness.diagnostics().replacementRetries, 3, "one retry per demand")

			harness.setPlayers({})
			Fixtures.expect(harness.step(11.03).ok, "all retained demands recover")
			local recovered = harness.snapshot()
			Fixtures.equal(recovered.activeCount, 26, "multiple recovery reaches target")
			Fixtures.equal(recovered.pendingReplacementCount, 0, "multiple demand consumed")
			Fixtures.assertUniqueOccupancy(recovered)

			local selected = recovered.pickups[1]
			local claim =
				harness.claim(roster[1], selected.id, selected.generation, selected.position, 11.04)
			Fixtures.expect(claim.ok, "stale-round setup claim")
			harness.setPlayers({ { userId = roster[1], position = selected.position } })
			Fixtures.expect(harness.step(21.04).ok, "stale-round setup exhaustion")
			Fixtures.equal(
				harness.snapshot().pendingReplacementCount,
				1,
				"one pending before transition"
			)
			Fixtures.expect(
				harness.applyRound({
					phase = "Transition",
					roundId = 1,
					seed = seed,
					rosterUserIds = roster,
					activeRosterUserIds = roster,
				}, 21.05).ok,
				"transition cancels pending demand"
			)
			Fixtures.equal(harness.snapshot().pendingReplacementCount, 0, "transition clears retry")
			harness.setPlayers({})
			Fixtures.expect(
				harness.applyRound({
					phase = "Phase1Opening",
					roundId = 2,
					seed = seed + 1,
					rosterUserIds = roster,
					activeRosterUserIds = roster,
				}, 22).ok,
				"next round starts clean"
			)
			Fixtures.expect(harness.step(40).ok, "past stale retry")
			Fixtures.equal(
				harness.snapshot().activeCount,
				26,
				"stale retry cannot overfill next round"
			)
			Fixtures.equal(
				harness.snapshot().pendingReplacementCount,
				0,
				"no stale-round resurrection"
			)
			return {
				blockedActive = blocked.activeCount,
				blockedPending = blocked.pendingReplacementCount,
				retryAt = blocked.nextReplacementRetryAt,
				recoveredActive = recovered.activeCount,
				retries = harness.diagnostics().replacementRetries,
				nextRoundActive = harness.snapshot().activeCount,
			}
		end,
	},
	{
		name = "altar-clearance-blocks-retry-and-authored-risk-alone-bypasses-it",
		class = "failure",
		run = function(seed: number): unknown
			local roster = Fixtures.roster(6)
			local altarBlockedSockets = Fixtures.gridSockets(26, Vector3.new(100, 0, 0))
			table.insert(altarBlockedSockets, {
				id = "ALTAR-NORMAL",
				sectorId = "NORTH",
				position = Vector3.new(24.999, 0, 0),
				authoredRisk = false,
			})
			local blockedHarness = SpawnModel.new({
				seed = seed,
				sockets = altarBlockedSockets,
				altarPosition = Vector3.zero,
				rngFactory = Fixtures.boundaryRngFactory(false),
			})
			Fixtures.start(blockedHarness, 6)
			local selected = blockedHarness.snapshot().pickups[1]
			local claim = blockedHarness.claim(
				roster[1],
				selected.id,
				selected.generation,
				selected.position,
				0
			)
			Fixtures.expect(claim.ok, "altar-blocked setup claim")
			blockedHarness.setPlayers({ { userId = roster[1], position = selected.position } })
			Fixtures.expect(blockedHarness.step(10).ok, "altar and player clearances block retry")
			Fixtures.equal(
				blockedHarness.snapshot().activeCount,
				25,
				"altar-blocked demand retained"
			)
			Fixtures.equal(
				blockedHarness.snapshot().pendingReplacementCount,
				1,
				"altar-blocked pending"
			)
			blockedHarness.setPlayers({})
			Fixtures.expect(blockedHarness.step(11).ok, "player movement restores valid source")
			Fixtures.equal(
				blockedHarness.snapshot().activeCount,
				26,
				"altar-blocked fixture recovers"
			)

			local riskSockets = Fixtures.gridSockets(25, Vector3.new(100, 0, 0))
			table.insert(riskSockets, {
				id = "ALTAR-RISK",
				sectorId = "NORTH",
				position = Vector3.zero,
				authoredRisk = true,
			})
			local riskHarness = SpawnModel.new({
				seed = seed,
				sockets = riskSockets,
				altarPosition = Vector3.zero,
				rngFactory = Fixtures.boundaryRngFactory(false),
			})
			Fixtures.start(riskHarness, 6)
			local riskPickup = nil
			for _, pickup in riskHarness.snapshot().pickups do
				if pickup.socketId == "ALTAR-RISK" then
					riskPickup = pickup
					break
				end
			end
			Fixtures.expect(riskPickup ~= nil, "authored risk pickup exists")
			if riskPickup == nil then
				error("TODO8_RISK_FIXTURE_INVALID")
			end
			local riskClaim = riskHarness.claim(
				roster[1],
				riskPickup.id,
				riskPickup.generation,
				riskPickup.position,
				0
			)
			Fixtures.expect(riskClaim.ok, "risk pickup claim")
			riskHarness.setPlayers({ { userId = roster[1], position = Vector3.zero } })
			Fixtures.expect(riskHarness.step(10).ok, "risk replacement due")
			Fixtures.equal(
				riskHarness.snapshot().activeCount,
				26,
				"trusted risk bypasses both clearances"
			)
			Fixtures.equal(
				riskHarness.snapshot().pendingReplacementCount,
				0,
				"risk demand completed"
			)
			Fixtures.assertUniqueOccupancy(riskHarness.snapshot())
			return {
				altarBlockedPending = 1,
				playerMovedRecovery = blockedHarness.snapshot().activeCount,
				riskRecovery = riskHarness.snapshot().activeCount,
				invalidPlacements = 0,
			}
		end,
	},
	{
		name = "exhausted-clustered-malformed-and-cancel-resume",
		class = "failure",
		run = function(seed: number): unknown
			local sockets = Fixtures.gridSockets(26, Vector3.new(100, 0, 0))
			for _, socket in sockets do
				socket.position = Vector3.new(100, 0, 0)
			end
			local roster = Fixtures.roster(6)
			local clustered = {}
			for _, userId in roster do
				table.insert(clustered, { userId = userId, position = Vector3.new(100, 0, 0) })
			end
			local harness = SpawnModel.new({
				seed = seed,
				sockets = sockets,
				altarPosition = Vector3.zero,
			})
			harness.setPlayers(clustered)
			local startedAt = os.clock()
			Fixtures.start(harness, 6)
			local elapsed = os.clock() - startedAt
			Fixtures.expect(elapsed < 1, "exhausted placement bounded")
			Fixtures.equal(harness.snapshot().activeCount, 0, "cluster blocks all sockets")
			Fixtures.equal(harness.diagnostics().exhaustedSelections, 1, "bounded exhausted result")

			harness.setPlayers({})
			Fixtures.expect(harness.step(0.1).ok, "clearance recovery")
			Fixtures.equal(harness.snapshot().activeCount, 26, "supply recovers")
			Fixtures.assertUniqueOccupancy(harness.snapshot())
			Fixtures.assertTypeFloor(harness.snapshot())

			local duplicatePlayersOk = pcall(function()
				harness.setPlayers({
					{ userId = roster[1], position = Vector3.zero },
					{ userId = roster[1], position = Vector3.one },
				})
			end)
			Fixtures.equal(duplicatePlayersOk, false, "duplicate positions rejected")
			local pickup = harness.snapshot().pickups[1]
			Fixtures.equal(
				harness.claim(0, pickup.id, pickup.generation, pickup.position, 0.2).reason,
				"CLAIM_PLAYER_INVALID",
				"malformed player"
			)
			Fixtures.equal(
				harness.claim(roster[1], "", 0, pickup.position, 0.21).reason,
				"CLAIM_REQUEST_INVALID",
				"malformed request"
			)
			Fixtures.equal(
				harness.claim(
					roster[1],
					pickup.id,
					pickup.generation,
					pickup.position + Vector3.new(10.001, 0, 0),
					0.22
				).reason,
				"CLAIM_PROXIMITY_INVALID",
				"proximity boundary"
			)
			Fixtures.equal(harness.step(0.1).reason, "SPAWN_TIME_REGRESSION", "time regression")
			Fixtures.equal(harness.step(0 / 0).reason, "SPAWN_TIME_INVALID", "non-finite time")

			local accepted =
				harness.claim(roster[1], pickup.id, pickup.generation, pickup.position, 0.3)
			Fixtures.expect(accepted.ok, "pre-cancel claim")
			Fixtures.expect(
				harness.applyRound({
					phase = "WAITING_FOR_6",
					roundId = 1,
					seed = nil,
					rosterUserIds = {},
					activeRosterUserIds = {},
				}, 0.4).ok,
				"cancel"
			)
			Fixtures.equal(harness.snapshot().activeCount, 0, "cancel cleanup")
			Fixtures.expect(
				harness.applyRound({
					phase = "Phase1Opening",
					roundId = 1,
					seed = seed,
					rosterUserIds = roster,
					activeRosterUserIds = roster,
				}, 0.5).ok,
				"resume"
			)
			Fixtures.expect(harness.step(20).ok, "past cancelled timer")
			Fixtures.equal(harness.snapshot().activeCount, 26, "resume target")
			Fixtures.assertUniqueOccupancy(harness.snapshot())
			Fixtures.assertTypeFloor(harness.snapshot())
			Fixtures.expect(harness.diagnostics().staleTimers >= 1, "cancelled timer invalidated")
			return {
				clusteredPlayers = #clustered,
				blockedSockets = #sockets,
				invalidPlacements = 0,
				boundedSeconds = elapsed,
				recoveredActive = harness.snapshot().activeCount,
				malformedRejected = 5,
				staleTimers = harness.diagnostics().staleTimers,
			}
		end,
	},
}

return table.freeze(tests)
