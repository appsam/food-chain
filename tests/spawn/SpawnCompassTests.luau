--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local Fixtures = require(script.Parent.SpawnFixtures)

local tests = {
	{
		name = "selected-recipe-compass-throttle-and-required-filter",
		class = "happy",
		run = function(seed: number): unknown
			local harness = SpawnModel.new({
				seed = seed,
				sockets = Fixtures.authoredSockets(),
				altarPosition = Vector3.zero,
			})
			Fixtures.start(harness, 1)
			local userId = Fixtures.roster(1)[1]
			Fixtures.equal(
				harness.setSelectedRecipe(userId, "NotARecipe").reason,
				"COMPASS_RECIPE_INVALID",
				"invalid recipe"
			)
			Fixtures.equal(
				harness.setSelectedRecipe(userId + 1, "Predator").reason,
				"COMPASS_PLAYER_NOT_ROSTERED",
				"non-roster recipe selection"
			)
			Fixtures.expect(harness.setSelectedRecipe(userId, "Predator").ok, "select recipe")

			local snapshot = harness.snapshot()
			local origin = snapshot.pickups[1].position
			for _, pickup in snapshot.pickups do
				if pickup.ingredientId ~= "Claw" and pickup.ingredientId ~= "Fang" then
					origin = pickup.position
					break
				end
			end
			harness.setPlayers({ { userId = userId, position = origin } })
			local expected = nil
			local expectedDistance = math.huge
			for _, pickup in snapshot.pickups do
				if pickup.ingredientId == "Claw" or pickup.ingredientId == "Fang" then
					local distance = (pickup.position - origin).Magnitude
					if
						distance < expectedDistance
						or (
							distance == expectedDistance
							and expected ~= nil
							and pickup.id < expected.id
						)
					then
						expected = pickup
						expectedDistance = distance
					end
				end
			end
			Fixtures.expect(expected ~= nil, "required pickup exists")
			local supplyBefore = Fixtures.signature(snapshot)
			local first = harness.requestCompass(userId, 0)
			Fixtures.expect(first.ok and first.ping ~= nil, "first compass")
			if first.ping == nil or expected == nil then
				error("TODO8_COMPASS_UNREACHABLE")
			end
			Fixtures.equal(first.ping.pickupId, expected.id, "nearest required pickup")
			Fixtures.expect(
				first.ping.ingredientId == "Claw" or first.ping.ingredientId == "Fang",
				"required ingredient only"
			)
			for key in first.ping do
				Fixtures.expect(
					key ~= "socketId" and key ~= "futurePosition",
					"no future supply reveal"
				)
			end
			Fixtures.equal(
				Fixtures.signature(harness.snapshot()),
				supplyBefore,
				"compass does not mutate supply"
			)

			local normalEarly = harness.requestCompass(userId, 19.999)
			Fixtures.equal(normalEarly.reason, "COMPASS_THROTTLED", "normal early throttle")
			Fixtures.equal(normalEarly.retryAt, 20, "normal retry boundary")
			Fixtures.expect(harness.requestCompass(userId, 20).ok, "normal 20 second boundary")
			local roster = Fixtures.roster(1)
			Fixtures.expect(
				harness.applyRound({
					phase = "Phase1Frenzy",
					roundId = 1,
					seed = nil,
					rosterUserIds = roster,
					activeRosterUserIds = roster,
				}, 20).ok,
				"frenzy phase"
			)
			local frenzyEarly = harness.requestCompass(userId, 29.999)
			Fixtures.equal(frenzyEarly.reason, "COMPASS_THROTTLED", "frenzy early throttle")
			Fixtures.equal(frenzyEarly.retryAt, 30, "frenzy retry boundary")
			Fixtures.expect(harness.requestCompass(userId, 30).ok, "frenzy 10 second boundary")
			Fixtures.equal(
				harness.requestCompass(userId + 1, 30).reason,
				"COMPASS_PLAYER_NOT_ACTIVE_ROSTER",
				"late player compass"
			)
			Fixtures.expect(
				harness.applyRound({
					phase = "Transition",
					roundId = 1,
					seed = nil,
					rosterUserIds = roster,
					activeRosterUserIds = roster,
				}, 31).ok,
				"transition"
			)
			Fixtures.equal(
				harness.requestCompass(userId, 31).reason,
				"COMPASS_PHASE_LOCKED",
				"transition compass lock"
			)
			return {
				recipe = "Predator",
				nearestIngredient = first.ping.ingredientId,
				normalSeconds = 20,
				frenzySeconds = 10,
				supplyMutationsFromRequests = 0,
				futureSocketFields = 0,
			}
		end,
	},
}

return table.freeze(tests)
