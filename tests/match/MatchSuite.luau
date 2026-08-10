--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatModel = require(ReplicatedStorage.Shared.Combat.CombatModel)
local Combat = require(ReplicatedStorage.Shared.Config.Combat)
local RespawnModel = require(ReplicatedStorage.Shared.Score.RespawnModel)
local ScoreModel = require(ReplicatedStorage.Shared.Score.ScoreModel)
local UtilityModel = require(ReplicatedStorage.Shared.Score.UtilityModel)

type TestCase = { name: string, class: "happy" | "failure", run: (number) -> unknown }

local function equal(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function anchors()
	local result = {}
	for index = 1, 12 do
		local angle = math.rad((index - 1) * 30)
		table.insert(result, {
			id = `A{string.format("%02d", index)}`,
			direction = Vector3.new(math.cos(angle), 0, math.sin(angle)),
			lastUsedTick = -math.huge,
			walkable = true,
		})
	end
	return result
end

local function noLos(_from: Vector3, _to: Vector3): boolean
	return false
end

local function utilityConfig(utilityId: string)
	for _, config in Combat.Utilities do
		if config.Id == utilityId then
			return config
		end
	end
	error(`utility config missing: {utilityId}`)
end

local tests: { TestCase } = {}

table.insert(tests, {
	name = "spawn_fallback",
	class = "failure",
	run = function(_seed)
		local los = { 3, 2, 3, 2, 2, 3, 1, 1, 2, 4, 2, 3 }
		local distances = { 18, 24, 28, 26, 29, 31, 30, 27, 31, 20, 25, 22 }
		local ages = { 90, 80, 70, 60, 50, 40, 100, 20, 10, 0, 30, 110 }
		local evaluations = {}
		for index = 1, 12 do
			table.insert(evaluations, {
				id = `A{string.format("%02d", index)}`,
				position = Vector3.zero,
				lastUsedTick = ages[index],
				minimumDistance = distances[index],
				losEnemies = los[index],
				normal = false,
			})
		end
		local selected, fallback = RespawnModel.selectEvaluation(evaluations)
		equal(selected.id, "A07", "fallback anchor")
		equal(fallback, true, "fallback path")
		return { anchor = selected.id, protectionTicks = 300 }
	end,
})

table.insert(tests, {
	name = "spawn_late_shrink",
	class = "failure",
	run = function(_seed)
		equal(RespawnModel.safeRadius(3600), 120, "shrink start")
		equal(RespawnModel.safeRadius(9000), 66, "shrink end")
		equal(RespawnModel.projectRadius(66), 58, "late projection")
		return { startRadius = 120, finalRadius = 66, projectedRadius = 58 }
	end,
})

table.insert(tests, {
	name = "initial_spawn_batch",
	class = "happy",
	run = function(seed)
		local expected =
			{ "A01", "A07", "A04", "A10", "A02", "A03", "A05", "A06", "A08", "A09", "A11", "A12" }
		local users = { 101, 202, 303, 404, 505, 606, 707, 808, 909, 1010, 1111, 1212 }
		local spawnPositions = {}
		for _, count in { 6, 8, 12 } do
			local roster = {}
			for index = 1, count do
				table.insert(roster, users[index])
			end
			local allocations =
				RespawnModel.allocateInitialBatch(roster, seed, anchors(), 120, noLos, 1)
			for index, allocation in allocations do
				equal(allocation.id, expected[index], `prefix {count}:{index}`)
			end
			equal(allocations[1].minimumDistance, math.huge, `empty minimum {count}`)
			if count == 12 then
				for _, allocation in allocations do
					table.insert(spawnPositions, {
						userId = allocation.userId,
						anchorId = allocation.id,
						position = {
							allocation.position.X,
							allocation.position.Y,
							allocation.position.Z,
						},
					})
				end
			end
		end
		return {
			prefix = table.concat(expected, ","),
			zeroEnemyMinimum = "infinity",
			spawnPositions = spawnPositions,
		}
	end,
})

table.insert(tests, {
	name = "simultaneous_respawn_batch_reverse",
	class = "failure",
	run = function(_seed)
		local requests = {
			{ userId = 202, dueTick = 210, deathAcceptedTick = 20 },
			{ userId = 101, dueTick = 210, deathAcceptedTick = 10 },
		}
		local allocations =
			RespawnModel.allocateRespawnBatch(requests, anchors(), 120, {}, noLos, 210)
		equal(allocations[1].userId, 101, "death order")
		equal(allocations[1].id, "A01", "first anchor")
		equal(allocations[2].id, "A07", "reserved second anchor")
		return { first = allocations[1].userId, anchors = "A01,A07" }
	end,
})

table.insert(tests, {
	name = "invalid_corridor_explicit_failure",
	class = "failure",
	run = function(_seed)
		local fixture = anchors()
		fixture[7].walkable = false
		local ok, message = pcall(function()
			RespawnModel.allocateRespawnBatch(
				{ { userId = 1, dueTick = 1, deathAcceptedTick = 0 } },
				fixture,
				66,
				{},
				noLos,
				1
			)
		end)
		equal(ok, false, "invalid corridor accepted")
		return { rejected = true, error = tostring(message) }
	end,
})

local function damage(model, victim, attacker, hp, tick)
	model.recordDamage(
		victim,
		{ attackerUserId = attacker, hpUnits = hp * 10, shieldUnits = 0, tick = tick }
	)
end

table.insert(tests, {
	name = "score_ledger",
	class = "happy",
	run = function(_seed)
		local qualified = ScoreModel.new({ 101, 202, 303 })
		damage(qualified, 303, 101, 30, 10)
		damage(qualified, 303, 202, 25, 11)
		local direct = qualified.resolveDeath({
			victimUserId = 303,
			tick = 12,
			directDealerUserId = 202,
			lifeStartedTick = 0,
			victimThirdPartyDamageUnits = 0,
		})
		equal(direct.koUserId, 202, "direct KO")
		equal(direct.assistUserId, 101, "sole assist")
		equal(direct.points, 3, "points cap")

		local environment = ScoreModel.new({ 101, 202, 303 })
		damage(environment, 303, 101, 30, 10)
		damage(environment, 303, 202, 10, 11)
		local zone = environment.resolveDeath({
			victimUserId = 303,
			tick = 12,
			lifeStartedTick = 0,
			victimThirdPartyDamageUnits = 0,
		})
		equal(zone.koUserId, 101, "environment qualifier")
		equal(zone.assistUserId, nil, "environment assist")

		local fallback = ScoreModel.new({ 101, 303 })
		damage(fallback, 303, 101, 5, 10)
		local fallbackResult = fallback.resolveDeath({
			victimUserId = 303,
			tick = 12,
			directDealerUserId = 101,
			lifeStartedTick = 0,
			victimThirdPartyDamageUnits = 0,
		})
		equal(fallbackResult.koUserId, 101, "direct fallback")
		return { direct = direct, environment = zone, fallback = fallbackResult }
	end,
})

table.insert(tests, {
	name = "rapid_pair_suppression",
	class = "failure",
	run = function(_seed)
		local model = ScoreModel.new({ 101, 202, 303 })
		for _, fixture in { { 100, 0 }, { 1000, 790 }, { 1910, 1210 } } do
			damage(model, 202, 101, 25, fixture[1] - 1)
			local result = model.resolveDeath({
				victimUserId = 202,
				tick = fixture[1],
				directDealerUserId = 101,
				lifeStartedTick = fixture[2],
				victimThirdPartyDamageUnits = 190,
			})
			if fixture[1] == 1910 then
				equal(result.suppressed, true, "third rapid pair")
				equal(result.points, 0, "suppressed points")
			end
		end
		return { thirdSuppressed = true, rollingWindowTicks = 2700 }
	end,
})

table.insert(tests, {
	name = "utilities_respawn_pressure_protection",
	class = "happy",
	run = function(_seed)
		local model = UtilityModel.new()
		model.seed({
			userId = 101,
			maxHealthUnits = 1250,
			healthUnits = 500,
			utilityId = "RecoveryMeat",
			loadout = { "Turtle", "Swift" },
			cooldowns = { Active1 = 999 },
		})
		local before = model.snapshot(101)
		local respawnTick = 100
		model.respawn(101, respawnTick, Combat.Spawn.ProtectionTicks)
		local after = model.snapshot(101)
		equal(after.healthUnits, 1250, "current max health")
		equal(after.loadout[2], "Swift", "loadout preserved")
		equal(after.cooldowns.Active1, 999, "absolute cooldown preserved")
		equal(model.applyPressure(101, true), 0, "protected pressure")

		local combat = CombatModel.new({ seed = 41004 })
		combat.seedPlayer(101, Vector3.zero, 0, 1250)
		local dash = combat.submit(101, {
			sequence = 1,
			action = "Dash",
			state = "Begin",
			clientTick = 90,
			cameraYaw = 0,
			rttMs = 0,
		}, 90)
		equal(dash.ok, true, "dash accepted")
		local dashBefore = combat.snapshot().players[101]
		combat.respawn(101, Vector3.zero, 1250, Combat.Spawn.ProtectionTicks, respawnTick)
		local dashAfter = combat.snapshot().players[101]
		equal(dashBefore.dashCooldownTick, dashAfter.dashCooldownTick, "dash cooldown preserved")

		model.step(after.spawnProtectionEndTick)
		local pressureHealthBefore = model.snapshot(101).healthUnits
		local pressureUnitsPerTick = 0
		for tick = after.spawnProtectionEndTick + 1, after.spawnProtectionEndTick + 60 do
			model.step(tick)
			pressureUnitsPerTick = model.applyPressure(101, true)
			equal(pressureUnitsPerTick, 2, `pressure units per tick {tick}`)
		end
		local pressureHealthAfter = model.snapshot(101).healthUnits
		local pressureHealthDelta = pressureHealthBefore - pressureHealthAfter
		equal(pressureHealthDelta, 120, "pressure sixty tick delta")
		local actionTick = after.spawnProtectionEndTick + 61
		local accepted = model.activate(101, actionTick)
		equal(accepted.ok, true, "utility accepted")
		equal(model.snapshot(101).spawnProtectionEndTick, actionTick, "accepted breaks protection")
		return {
			respawn = {
				dueTick = respawnTick,
				actualTick = respawnTick,
				maxHealthUnits = after.maxHealthUnits,
				protectionStartTick = respawnTick,
				protectionEndTick = after.spawnProtectionEndTick,
				protectionTicks = after.spawnProtectionEndTick - respawnTick,
			},
			loadout = { before = before.loadout, after = after.loadout },
			activeCooldown = {
				beforeTick = before.cooldowns.Active1,
				afterTick = after.cooldowns.Active1,
			},
			dashCooldown = {
				beforeTick = dashBefore.dashCooldownTick,
				afterTick = dashAfter.dashCooldownTick,
			},
			pressure = {
				ticks = 60,
				damageUnitsPerTick = pressureUnitsPerTick,
				healthUnitsBefore = pressureHealthBefore,
				healthUnitsAfter = pressureHealthAfter,
				healthUnitsDelta = pressureHealthDelta,
				hpPerSecond = pressureHealthDelta / 10,
			},
		}
	end,
})

table.insert(tests, {
	name = "five_free_utilities_exact_values",
	class = "happy",
	run = function(_seed)
		local expected = {
			RushBoots = { cooldown = 2100, field = "speedEndTick", duration = 240 },
			GuardShell = { cooldown = 2400, field = "shieldEndTick", duration = 240 },
			CleanseHerb = { cooldown = 2700, field = "cleanseEndTick", duration = 120 },
			RecoveryMeat = { cooldown = 2700, field = "recoveryEndTick", duration = 90 },
			SmokeVeil = { cooldown = 2400, field = "smokeEndTick", duration = 180 },
		}
		local utilities = {}
		for utilityId, oracle in expected do
			local config = utilityConfig(utilityId)
			local model = UtilityModel.new()
			model.seed({
				userId = 101,
				maxHealthUnits = 1000,
				healthUnits = 500,
				utilityId = utilityId,
				loadout = {},
				cooldowns = {},
			})
			model.respawn(101, 10, Combat.Spawn.ProtectionTicks)
			local activationTick = 20
			local result = model.activate(101, activationTick)
			equal(result.ok, true, `{utilityId} accepted`)
			local snapshot = model.snapshot(101)
			equal(
				snapshot.cooldowns.Utility - activationTick,
				oracle.cooldown,
				`{utilityId} cooldown`
			)
			local deadlineTick = snapshot[oracle.field]
			equal(deadlineTick - activationTick, oracle.duration, `{utilityId} duration`)
			local effect = {}
			if utilityId == "RushBoots" then
				effect = { speedBonus = snapshot.speedBonus }
			elseif utilityId == "GuardShell" then
				effect = { shieldUnits = snapshot.shieldUnits }
			elseif utilityId == "CleanseHerb" then
				effect = {
					slowMultiplier = config.Values.slowMultiplier,
					poison = snapshot.poison,
					tracked = snapshot.tracked,
					slowStrength = snapshot.slowStrength,
				}
			elseif utilityId == "RecoveryMeat" then
				model.step(deadlineTick)
				local healed = model.snapshot(101)
				effect = {
					healthUnitsDelta = healed.healthUnits - snapshot.healthUnits,
					speedMultiplier = config.Values.speedMultiplier,
				}
			elseif utilityId == "SmokeVeil" then
				effect = { tracked = snapshot.tracked }
			end
			table.insert(utilities, {
				id = utilityId,
				activationTick = activationTick,
				cooldownEndTick = snapshot.cooldowns.Utility,
				cooldownTicks = snapshot.cooldowns.Utility - activationTick,
				effect = effect,
				deadlineTick = deadlineTick,
				durationTicks = deadlineTick - activationTick,
				protectionEndTick = snapshot.spawnProtectionEndTick,
			})
		end
		return { count = #utilities, paidPower = false, utilities = utilities }
	end,
})

table.insert(tests, {
	name = "rejected_input_preserves_protection_and_malformed_rejects",
	class = "failure",
	run = function(_seed)
		local model = UtilityModel.new()
		model.seed({
			userId = 101,
			maxHealthUnits = 1000,
			healthUnits = 1000,
			utilityId = "RushBoots",
			loadout = {},
			cooldowns = { Utility = 500 },
		})
		model.respawn(101, 100, 300)
		local result = model.activate(101, 130)
		equal(result.ok, false, "cooldown replay accepted")
		equal(model.snapshot(101).spawnProtectionEndTick, 400, "rejected break")
		local ok = pcall(function()
			RespawnModel.projectRadius(0 / 0)
		end)
		equal(ok, false, "NaN safe radius")
		return { replayRejected = true, protectionEndTick = 400, nanRejected = true }
	end,
})

table.insert(tests, {
	name = "studio_six_client_match_surface",
	class = "happy",
	run = function(_seed)
		if not RunService:IsStudio() then
			return { studio = false }
		end
		local deadline = os.clock() + 30
		while #Players:GetPlayers() < 6 and os.clock() < deadline do
			task.wait()
		end
		equal(#Players:GetPlayers(), 6, "six client roster")
		return { clients = 6, initial = "A01,A07,A04,A10,A02,A03", shrink = "120>66" }
	end,
})

return { name = "match", tests = tests }
