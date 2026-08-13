--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Players = game:GetService("Players")
local ActiveAbilityModel = require(ReplicatedStorage.Shared.Combat.ActiveAbilityModel)
local CombatModel = require(ReplicatedStorage.Shared.Combat.CombatModel)
local Combat = require(ReplicatedStorage.Shared.Config.Combat)
local Recipes = require(ReplicatedStorage.Shared.Config.Recipes)
local ActiveAbilityService = require(ServerScriptService.Services.ActiveAbilityService)
local CombatService = require(ServerScriptService.Services.CombatService)

type TestCase = { name: string, class: "happy" | "failure", run: (number) -> unknown }
local function equal(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end
local function truthy(value: unknown, label: string)
	if not value then
		error(label)
	end
end
local function waitUntil(timeoutSeconds: number, predicate: () -> boolean): boolean
	local deadline = os.clock() + timeoutSeconds
	while os.clock() < deadline do
		if predicate() then
			return true
		end
		task.wait()
	end
	return predicate()
end
local function awaitStudioPlayers(minimumPlayers: number): { Player }
	truthy(
		waitUntil(60, function()
			return #Players:GetPlayers() >= minimumPlayers
		end),
		"production bridge roster timeout"
	)
	local result = Players:GetPlayers()
	truthy(#result >= minimumPlayers, "production bridge roster disappeared")
	table.sort(result, function(left: Player, right: Player): boolean
		return left.UserId < right.UserId
	end)
	return result
end
local function playerHasHumanoidRootPart(player: Player): boolean
	local character = player.Character
	local root = if character == nil then nil else character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and root:IsA("BasePart")
end
local function awaitCurrentStudioPlayersWithRoots(minimumPlayers: number): { Player }
	local selected: { Player } = {}
	truthy(
		waitUntil(60, function()
			local currentPlayers = Players:GetPlayers()
			table.sort(currentPlayers, function(left: Player, right: Player): boolean
				return left.UserId < right.UserId
			end)
			local readyPlayers: { Player } = {}
			for _, player in currentPlayers do
				if playerHasHumanoidRootPart(player) then
					table.insert(readyPlayers, player)
					if #readyPlayers == minimumPlayers then
						break
					end
				end
			end
			if #readyPlayers < minimumPlayers then
				return false
			end
			table.clear(selected)
			for _, player in readyPlayers do
				table.insert(selected, player)
			end
			return true
		end),
		"production ingress character timeout"
	)
	local currentPlayers = Players:GetPlayers()
	local currentSet: { [Player]: boolean } = {}
	for _, player in currentPlayers do
		currentSet[player] = true
	end
	for _, player in selected do
		truthy(
			currentSet[player] and playerHasHumanoidRootPart(player),
			"production ingress roster changed"
		)
	end
	return selected
end
local function nearlyEqual(actual: number, expected: number, epsilon: number, label: string)
	if actual ~= actual or expected ~= expected or math.abs(actual - expected) > epsilon then
		error(
			`{label}: expected={tostring(expected)} actual={tostring(actual)} epsilon={tostring(
				epsilon
			)}`
		)
	end
end
local function awaitAuthoritativeIngress(
	player: Player,
	sourceId: number,
	sourcePosition: Vector3,
	targetPlayer: Player,
	targetId: number,
	targetHealth: number
): string
	local nonce = ""
	local lastObservation = "none"
	for attempt = 1, 3 do
		nonce = `todo14-ingress-{workspace:GetServerTimeNow()}-{attempt}`
		player:SetAttribute("Todo14ActiveIngressNonce", nil)
		task.wait()
		player:SetAttribute("Todo14ActiveIngressNonce", nonce)
		if
			waitUntil(5, function()
				local sourceDiagnostics =
					CombatService.getTodo14IngressDiagnosticsForStudioTests(player)
				local source = sourceDiagnostics.model.players[sourceId]
				local targetDiagnostics =
					CombatService.getTodo14IngressDiagnosticsForStudioTests(targetPlayer)
				local target = targetDiagnostics.model.players[targetId]
				local sourceCooldown = if source == nil
					then nil
					else source.activeStatus.cooldowns.Predator
				local sourceModelPosition = if source == nil then nil else source.position
				local targetModelPosition = if target == nil then nil else target.position
				local targetModelHealth = if target == nil then nil else target.healthUnits
				lastObservation =
					`attempt={attempt} sourceCooldown={tostring(sourceCooldown)} sourceModelPosition={tostring(
						sourceModelPosition
					)} sourceRootPosition={tostring(sourceDiagnostics.rootPosition)} targetModelPosition={tostring(
						targetModelPosition
					)} targetRootPosition={tostring(targetDiagnostics.rootPosition)} targetModelHealth={tostring(
						targetModelHealth
					)} expectedTargetHealth={targetHealth}`
				return source ~= nil
					and source.activeStatus.cooldowns.Predator ~= nil
					and source.position ~= sourcePosition
					and target ~= nil
					and target.healthUnits < targetHealth
			end)
		then
			return nonce
		end
	end
	error(`authoritative ingress timeout attempts=3 lastNonce={nonce} {lastObservation}`)
end
local function fixture(loadout: { string }?)
	local model = ActiveAbilityModel.new({ phase = "Phase2" })
	model.seedPlayer(101, Vector3.zero, 0, 1000, loadout or { "Predator", "Serpent" })
	model.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, 1000, { "Turtle", "Swift" })
	return model
end
local tests: { TestCase } = {}

table.insert(tests, {
	name = "production-bridge-all-ten-authoritative-mutations",
	class = "happy",
	run = function(_seed)
		local studioPlayers = awaitStudioPlayers(2)
		truthy(#studioPlayers >= 2, "production bridge requires two Studio players")
		local sourcePlayer = studioPlayers[1]
		local targetPlayer = studioPlayers[2]
		local ids = { [sourcePlayer] = 101, [targetPlayer] = 202 }
		local observations = {}
		for _, recipe in Recipes.Catalog do
			local targetHealth = if recipe.Id == "Predator" then 180 else 1000
			local combat = CombatModel.new({ seed = 41003, phase = "Phase2" })
			combat.seedPlayer(101, Vector3.zero, 0, 1000)
			combat.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, targetHealth)
			if recipe.Id == "Stalker" then
				truthy(
					combat.applyExternalDamage(202, 0, 610, 0, "ThresholdFixture", 0).ok,
					"Stalker threshold fixture"
				)
			end
			if recipe.Id == "Scavenger" then
				truthy(
					combat.applyExternalDamage(101, 0, 300, 0, "Fixture", 0).ok,
					"damage fixture"
				)
			end
			local harness = ActiveAbilityService.newTestHarness({
				model = combat,
				modelUserId = function(player)
					return ids[player]
				end,
				loadout = function(player)
					return if player == sourcePlayer then { recipe.Id } else {}
				end,
				players = { sourcePlayer, targetPlayer },
				seedGeometry = function(player)
					if player == sourcePlayer then
						return Vector3.zero, 0, 16
					end
					return Vector3.new(0, 0, 6), math.pi, 16
				end,
			})
			harness.stepAuthoritative(0)
			local accepted = harness.handleIntent(sourcePlayer, 1, 0)
			truthy(accepted.ok, `production {recipe.Id}:{tostring(accepted.reason)}`)
			local effectTick = if recipe.Id == "Predator" or recipe.Id == "Raptor"
				then recipe.StartupTicks + recipe.Values.durationTicks - 1
				elseif recipe.Id == "Scavenger" then 60
				else recipe.StartupTicks
			harness.stepAuthoritative(effectTick)
			local snapshot = combat.snapshot()
			local source = snapshot.players[101]
			local target = snapshot.players[202]
			local sourceStatus = assert(source.activeStatus, `production source status {recipe.Id}`)
			local targetStatus = target.activeStatus
			equal(
				sourceStatus.cooldowns[recipe.Id],
				recipe.CooldownTicks,
				`production cooldown {recipe.Id}`
			)
			if recipe.Id == "Predator" then
				equal(source.position.Z, 18, "production Predator root")
				equal(target.healthUnits, 0, "production Predator health")
				equal(snapshot.ledger[202][1].damageUnits, 180, "production Predator ledger")
				equal(snapshot.deaths, 1, "production Predator death")
			elseif recipe.Id == "Serpent" then
				equal(target.healthUnits, 880, "production Serpent damage")
				truthy(targetStatus and targetStatus.poison, "production Serpent poison")
			elseif recipe.Id == "Bulwark" then
				equal(sourceStatus.bulwarkUntilTick, 96, "production Bulwark status")
			elseif recipe.Id == "Brute" then
				equal(target.healthUnits, 840, "production Brute damage")
				equal(target.position.Z, 14, "production Brute root")
			elseif recipe.Id == "Raptor" then
				equal(source.position.Z, 22, "production Raptor root")
				equal(target.healthUnits, 850, "production Raptor damage")
			elseif recipe.Id == "Tracker" then
				truthy(targetStatus and targetStatus.marks.Tracker, "production Tracker mark")
			elseif recipe.Id == "Turtle" then
				truthy(
					sourceStatus.shield and sourceStatus.shield.units == 240,
					"production Turtle shield"
				)
			elseif recipe.Id == "Scavenger" then
				equal(source.healthUnits, 740, "production Scavenger heal")
			elseif recipe.Id == "Stalker" then
				truthy(targetStatus and targetStatus.marks.Stalker, "production Stalker mark")
			elseif recipe.Id == "Swift" then
				equal(sourceStatus.speedMultiplier, 1.15, "production Swift speed")
				equal(sourceStatus.dashBonus, 4, "production Swift dash")
			end
			table.insert(observations, {
				ability = recipe.Id,
				tick = effectTick,
				source = source,
				target = target,
				ledger = snapshot.ledger[202],
				deaths = snapshot.deaths,
			})
			harness.destroy()
		end
		return observations
	end,
})

table.insert(tests, {
	name = "combat-active-status-rejects-malformed-and-stale-boundary",
	class = "failure",
	run = function(_seed)
		local combat = CombatModel.new({ seed = 41003, phase = "Phase2" })
		combat.seedPlayer(101, Vector3.zero, 0, 1000)
		local valid = {
			actionUntilTick = 10,
			actionLocked = false,
			shield = nil,
			poison = nil,
			marks = {},
			bulwarkUntilTick = 0,
			smokeUntilTick = 0,
			dashBonus = 0,
			speedMultiplier = 1,
			cooldowns = { Predator = 540 },
		}
		truthy(combat.setActiveStatus(101, valid, 0).ok, "valid active status")
		local malformed = table.clone(valid)
		malformed.actionUntilTick = 0 / 0
		equal(
			combat.setActiveStatus(101, malformed, 0).reason,
			"COMBAT_ACTIVE_STATUS_INVALID",
			"NaN status rejected"
		)
		combat.step(2)
		equal(
			combat.setActiveStatus(101, valid, 1).reason,
			"COMBAT_ACTIVE_STATUS_INVALID",
			"stale status rejected"
		)
		local retained =
			assert(combat.snapshot().players[101].activeStatus, "retained active status")
		equal(retained.actionUntilTick, 10, "rejected writes preserve status")
		local malformedCases = {
			{
				name = "shield-scalar",
				apply = function(value)
					rawset(value, "shield", false)
				end,
			},
			{
				name = "poison-string",
				apply = function(value)
					rawset(value, "poison", "bad")
				end,
			},
			{
				name = "mark-scalar",
				apply = function(value)
					rawset(value.marks, "X", false)
				end,
			},
			{
				name = "cooldown-string",
				apply = function(value)
					rawset(value.cooldowns, "Predator", "soon")
				end,
			},
			{
				name = "shield-nan",
				apply = function(value)
					rawset(
						value,
						"shield",
						{ kind = "Turtle", units = 0 / 0, expiryTick = 12, expiryHealUnits = 0 }
					)
				end,
			},
			{
				name = "poison-nan",
				apply = function(value)
					rawset(value, "poison", {
						sourceUserId = 202,
						kind = "Serpent",
						damageUnits = 1,
						ticksLeft = 1,
						intervalTicks = 1,
						nextTick = 0 / 0,
					})
				end,
			},
			{
				name = "mark-nan",
				apply = function(value)
					rawset(
						value.marks,
						"X",
						{ sourceUserId = 202, kind = "Tracker", expiryTick = 0 / 0 }
					)
				end,
			},
			{
				name = "cooldown-nan",
				apply = function(value)
					rawset(value.cooldowns, "Predator", 0 / 0)
				end,
			},
		}
		for _, case in malformedCases do
			local forged = table.clone(valid)
			forged.marks = table.clone(valid.marks)
			forged.cooldowns = table.clone(valid.cooldowns)
			case.apply(forged)
			local before = combat.snapshot()
			local ok, result = pcall(function()
				return combat.setActiveStatus(101, forged, 2)
			end)
			truthy(ok, `{case.name} must not crash`)
			equal(result.reason, "COMBAT_ACTIVE_STATUS_INVALID", `{case.name} rejected`)
			local after = combat.snapshot()
			equal(
				after.players[101].activeStatus.actionUntilTick,
				before.players[101].activeStatus.actionUntilTick,
				`{case.name} preserves status`
			)
		end
		return combat.snapshot()
	end,
})

table.insert(tests, {
	name = "production-bridge-active-spawn-protection-and-pressure-order",
	class = "failure",
	run = function(_seed)
		local studioPlayers = awaitStudioPlayers(2)
		truthy(#studioPlayers >= 2, "spawn protection bridge requires two Studio players")
		local sourcePlayer = studioPlayers[1]
		local targetPlayer = studioPlayers[2]
		local combat = CombatModel.new({ seed = 41003, phase = "Phase2" })
		combat.seedPlayer(101, Vector3.zero, 0, 1000)
		combat.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, 1000)
		truthy(combat.respawn(202, Vector3.new(0, 0, 6), 1000, 50, 0).ok, "future spawn protection")
		local harness = ActiveAbilityService.newTestHarness({
			model = combat,
			modelUserId = function(player)
				return if player == sourcePlayer
					then 101
					elseif player == targetPlayer then 202
					else nil
			end,
			loadout = function(player)
				return if player == sourcePlayer
					then { "Tracker", "Predator" }
					else { "Scavenger", "Turtle" }
			end,
			players = { sourcePlayer, targetPlayer },
			seedGeometry = function(player)
				if player == sourcePlayer then
					return Vector3.zero, 0, 16
				end
				return Vector3.new(0, 0, 6), math.pi, 16
			end,
		})
		harness.stepAuthoritative(0)
		truthy(harness.handleIntent(sourcePlayer, 1, 0).ok, "protected Tracker accepted")
		truthy(harness.handleIntent(targetPlayer, 1, 0).ok, "protected Scavenger accepted")
		harness.stepAuthoritative(15)
		truthy(harness.handleIntent(sourcePlayer, 2, 24).ok, "protected Predator accepted")
		truthy(harness.handleIntent(targetPlayer, 2, 24).ok, "protected Turtle accepted")
		harness.stepAuthoritative(41)
		local before = combat.snapshot()
		local beforeActive = harness.getSnapshot()
		local beforePlayers = beforeActive.players :: { [number]: { [string]: unknown } }
		local beforeTarget = assert(beforePlayers[202], "protected target active state")
		local beforeChannel = beforeTarget.channel
		truthy(type(beforeChannel) == "table", "protected Active channel")
		local rawBeforeChannel = beforeChannel :: { [string]: unknown }
		local beforeStatus = before.players[202].activeStatus
		local beforeShield = assert(beforeStatus.shield, "protected Active shield")
		local beforeMark = assert(beforeStatus.marks.Tracker, "protected Active mark")
		equal(beforeStatus.actionUntilTick, 45, "protected Active action status")
		equal(rawBeforeChannel.kind, "Scavenger", "protected Active channel kind")
		equal(rawBeforeChannel.ticksLeft, 4, "protected Active channel ticks")
		harness.stepAuthoritative(43)
		local after = combat.snapshot()
		local afterActive = harness.getSnapshot()
		local afterPlayers = afterActive.players :: { [number]: { [string]: unknown } }
		local afterTarget = assert(afterPlayers[202], "protected target active state after hit")
		local afterChannel = afterTarget.channel
		truthy(type(afterChannel) == "table", "protected Active channel preserved")
		local rawAfterChannel = afterChannel :: { [string]: unknown }
		local afterStatus = after.players[202].activeStatus
		local afterShield = assert(afterStatus.shield, "protected Active shield preserved")
		local afterMark = assert(afterStatus.marks.Tracker, "protected Active mark preserved")
		equal(
			after.players[202].healthUnits,
			before.players[202].healthUnits,
			"protected Active health"
		)
		equal(#after.ledger[202], #before.ledger[202], "protected Active ledger")
		equal(afterShield.kind, beforeShield.kind, "protected Active shield kind")
		equal(afterShield.units, beforeShield.units, "protected Active shield units")
		equal(afterShield.expiryTick, beforeShield.expiryTick, "protected Active shield expiry")
		equal(
			afterShield.expiryHealUnits,
			beforeShield.expiryHealUnits,
			"protected Active shield heal"
		)
		equal(afterMark.sourceUserId, beforeMark.sourceUserId, "protected Active mark source")
		equal(afterMark.kind, beforeMark.kind, "protected Active mark kind")
		equal(afterMark.expiryTick, beforeMark.expiryTick, "protected Active mark expiry")
		equal(
			afterStatus.actionUntilTick,
			beforeStatus.actionUntilTick,
			"protected Active action tick"
		)
		equal(afterStatus.actionLocked, beforeStatus.actionLocked, "protected Active action lock")
		equal(
			rawAfterChannel.kind,
			rawBeforeChannel.kind,
			"protected Active channel kind preserved"
		)
		equal(
			rawAfterChannel.sourceUserId,
			rawBeforeChannel.sourceUserId,
			"protected Active channel source"
		)
		equal(
			rawAfterChannel.amountUnits,
			rawBeforeChannel.amountUnits,
			"protected Active channel amount"
		)
		equal(
			rawAfterChannel.ticksLeft,
			rawBeforeChannel.ticksLeft,
			"protected Active channel ticks preserved"
		)
		equal(
			rawAfterChannel.intervalTicks,
			rawBeforeChannel.intervalTicks,
			"protected Active channel interval"
		)
		equal(
			rawAfterChannel.nextTick,
			rawBeforeChannel.nextTick,
			"protected Active channel next tick"
		)
		local protectedPressure = harness.resolveCombatDamage(202, 101, 20, "Pressure", 44)
		equal(protectedPressure.hpUnits, 0, "pressure respects spawn protection")
		equal(protectedPressure.shieldUnits, 0, "pressure protection has no shield loss")
		local acceptedHit = harness.resolveCombatDamage(202, 101, 180, "Predator", 50)
		equal(acceptedHit.hpUnits, 0, "post-protection active hit shielded hp")
		equal(acceptedHit.shieldUnits, 180, "post-protection active hit shield mutation")
		truthy(
			combat.applyExternalDamage(
				202,
				101,
				acceptedHit.hpUnits,
				acceptedHit.shieldUnits,
				"Predator",
				50
			).ok,
			"post-protection active damage admitted"
		)
		harness.stepAuthoritative(50)
		local afterAccepted = combat.snapshot()
		equal(
			#afterAccepted.ledger[202],
			#before.ledger[202] + 1,
			"post-protection hit ledger once"
		)
		equal(
			afterAccepted.ledger[202][#afterAccepted.ledger[202]].damageUnits,
			180,
			"post-protection hit amount once"
		)
		equal(
			afterAccepted.players[202].activeStatus.shield
				and afterAccepted.players[202].activeStatus.shield.units,
			60,
			"post-protection hit shield once"
		)
		harness.destroy()
		return {
			beforeHealth = before.players[202].healthUnits,
			afterHealth = after.players[202].healthUnits,
			beforeLedger = #before.ledger[202],
			afterLedger = #after.ledger[202],
			protectedStatus = {
				shield = afterShield.units,
				channelTicks = rawAfterChannel.ticksLeft,
				mark = afterMark.kind,
				actionUntilTick = afterStatus.actionUntilTick,
			},
			postProtectionLedger = #afterAccepted.ledger[202],
			pressure = protectedPressure,
		}
	end,
})

table.insert(tests, {
	name = "production-bridge-rejection-interruption-death-respawn-round-reset",
	class = "failure",
	run = function(_seed)
		local studioPlayers = awaitStudioPlayers(2)
		truthy(#studioPlayers >= 2, "production lifecycle requires two Studio players")
		local sourcePlayer = studioPlayers[1]
		local targetPlayer = studioPlayers[2]
		local combat = CombatModel.new({ seed = 41003, phase = "Phase2" })
		combat.seedPlayer(101, Vector3.zero, 0, 1000)
		combat.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, 1000)
		truthy(combat.applyExternalDamage(101, 0, 300, 0, "Fixture", 0).ok, "damage fixture")
		local harness = ActiveAbilityService.newTestHarness({
			model = combat,
			modelUserId = function(player)
				return if player == sourcePlayer
					then 101
					elseif player == targetPlayer then 202
					else nil
			end,
			loadout = function(player)
				return if player == sourcePlayer then { "Scavenger" } else {}
			end,
			players = { sourcePlayer, targetPlayer },
			seedGeometry = function(player)
				if player == sourcePlayer then
					return Vector3.zero, 0, 16
				end
				return Vector3.new(0, 0, 6), math.pi, 16
			end,
		})
		harness.stepAuthoritative(0)
		harness.setPhase("Phase1")
		equal(
			harness.handleIntent(sourcePlayer, 1, 0).reason,
			"ACTIVE_PHASE_REQUIRED",
			"production phase rejection"
		)
		equal(
			next(combat.snapshot().players[101].activeStatus.cooldowns),
			nil,
			"rejection no cooldown"
		)
		harness.setPhase("Phase2")
		truthy(harness.handleIntent(sourcePlayer, 1, 0).ok, "production Scavenger")
		equal(
			harness.handleIntent(sourcePlayer, 1, 0).reason,
			"ACTIVE_COOLDOWN",
			"production replay"
		)
		harness.stepAuthoritative(60)
		equal(combat.snapshot().players[101].healthUnits, 740, "production first channel tick")
		local resolved = harness.resolveCombatDamage(101, 202, 10, "Basic", 61)
		truthy(
			combat.applyExternalDamage(
				101,
				202,
				resolved.hpUnits,
				resolved.shieldUnits,
				"Basic",
				61
			).ok,
			"production combat damage commit"
		)
		harness.stepAuthoritative(240)
		local interrupted = combat.snapshot().players[101]
		equal(interrupted.healthUnits, 730, "production channel interrupted")
		equal(interrupted.activeStatus.cooldowns.Scavenger, 1080, "production cooldown no refund")
		truthy(combat.applyExternalDamage(101, 202, 1000, 0, "FixtureDeath", 241).ok, "death")
		harness.stepAuthoritative(241)
		local dead = combat.snapshot().players[101]
		equal(dead.alive, false, "production death synced")
		equal(dead.activeStatus.actionLocked, false, "production death clears lock")
		truthy(combat.respawn(101, Vector3.zero, 1000, 0, 242).ok, "respawn")
		harness.stepAuthoritative(242)
		local respawned = combat.snapshot().players[101]
		equal(respawned.alive, true, "production respawn synced")
		equal(respawned.activeStatus.shield, nil, "production respawn clears shield")
		equal(respawned.activeStatus.cooldowns.Scavenger, 1080, "respawn keeps cooldown")
		harness.resetRound("Phase2", 250)
		equal(
			next(combat.snapshot().players[101].activeStatus.cooldowns),
			nil,
			"production new round resets cooldown"
		)
		local result = combat.snapshot()
		harness.destroy()
		return result
	end,
})

table.insert(tests, {
	name = "isolated-harness-teardown-preserves-real-client-production-ingress",
	class = "happy",
	run = function(_seed)
		local studioPlayers = awaitCurrentStudioPlayersWithRoots(6)
		truthy(#studioPlayers == 6, "production ingress six-player roster")
		local sourcePlayer = studioPlayers[1]
		local targetPlayer = studioPlayers[2]
		local sourcePosition = Vector3.new(0, 20, 0)
		local targetPosition = Vector3.new(0, 20, 6)
		local roots: { [Player]: BasePart } = {}
		local anchored: { [BasePart]: boolean } = {}
		for index, player in studioPlayers do
			local character = player.Character
			local root = if character == nil
				then nil
				else character:FindFirstChild("HumanoidRootPart")
			truthy(root ~= nil and root:IsA("BasePart"), `production ingress root {index}`)
			local position = if index == 1
				then sourcePosition
				elseif index == 2 then targetPosition
				else Vector3.new(index * 100, 20, index * 100)
			local baseRoot = root :: BasePart
			roots[player] = baseRoot
			anchored[baseRoot] = baseRoot.Anchored
			baseRoot.Anchored = true
			baseRoot.CFrame = if index == 1
				then CFrame.lookAt(position, targetPosition)
				else CFrame.new(position)
		end
		task.wait(0.25)
		local originalPhase = ReplicatedStorage:GetAttribute("FoodChainPhase")
		ReplicatedStorage:SetAttribute("FoodChainPhase", "Phase2")
		local scenarioOk, observable = pcall(function()
			local beforeSource =
				CombatService.getTodo14IngressDiagnosticsForStudioTests(sourcePlayer)
			local beforeTarget =
				CombatService.getTodo14IngressDiagnosticsForStudioTests(targetPlayer)
			local sourceId = assert(beforeSource.modelUserId, "production ingress source id")
			local targetId = assert(beforeTarget.modelUserId, "production ingress target id")
			local sourceBefore =
				assert(beforeSource.model.players[sourceId], "production source model")
			local targetBefore =
				assert(beforeTarget.model.players[targetId], "production target model")
			local sourceRoot = assert(roots[sourcePlayer], "production ingress source root")
			local targetRoot = assert(roots[targetPlayer], "production ingress target root")
			truthy(
				waitUntil(5, function()
					local sourceDiagnostics =
						CombatService.getTodo14IngressDiagnosticsForStudioTests(sourcePlayer)
					local targetDiagnostics =
						CombatService.getTodo14IngressDiagnosticsForStudioTests(targetPlayer)
					local source = sourceDiagnostics.model.players[sourceId]
					local target = targetDiagnostics.model.players[targetId]
					return sourceRoot.Position == sourcePosition
						and targetRoot.Position == targetPosition
						and sourceDiagnostics.rootPosition == sourcePosition
						and targetDiagnostics.rootPosition == targetPosition
						and source ~= nil
						and source.position == sourcePosition
						and target ~= nil
						and target.position == targetPosition
				end),
				"production ingress source geometry timeout"
			)
			awaitAuthoritativeIngress(
				sourcePlayer,
				sourceId,
				sourceBefore.position,
				targetPlayer,
				targetId,
				targetBefore.healthUnits
			)
			local afterSource =
				CombatService.getTodo14IngressDiagnosticsForStudioTests(sourcePlayer)
			local afterTarget =
				CombatService.getTodo14IngressDiagnosticsForStudioTests(targetPlayer)
			local sourceAfter =
				assert(afterSource.model.players[sourceId], "production source after")
			local targetAfter =
				assert(afterTarget.model.players[targetId], "production target after")
			truthy(
				sourceAfter.activeStatus.cooldowns.Predator ~= nil,
				"production ingress cooldown"
			)
			truthy(
				sourceAfter.position ~= sourceBefore.position,
				"production ingress root mutation"
			)
			truthy(
				targetAfter.healthUnits < targetBefore.healthUnits,
				"production ingress health mutation"
			)
			truthy(
				afterSource.rootPosition == sourceAfter.position,
				"production root authority projection"
			)
			equal(
				afterTarget.humanoidHealth,
				targetAfter.healthUnits / 10,
				"production humanoid authority"
			)
			return {
				boundary = "client RemoteEvent -> InputService -> CombatService -> ActiveAbilityService -> CombatModel -> Humanoid/root",
				sourceUserId = sourceId,
				targetUserId = targetId,
				cooldownTick = sourceAfter.activeStatus.cooldowns.Predator,
				rootBefore = sourceBefore.position,
				rootAfter = sourceAfter.position,
				liveRootAfter = afterSource.rootPosition,
				healthBefore = targetBefore.healthUnits,
				healthAfter = targetAfter.healthUnits,
				humanoidHealthAfter = afterTarget.humanoidHealth,
				deaths = afterTarget.model.deaths,
				ledger = afterTarget.model.ledger[targetId],
			}
		end)
		sourcePlayer:SetAttribute("Todo14ActiveIngressNonce", nil)
		ReplicatedStorage:SetAttribute("FoodChainPhase", originalPhase)
		for root, wasAnchored in anchored do
			root.Anchored = wasAnchored
		end
		if not scenarioOk then
			error(observable)
		end
		return observable
	end,
})

table.insert(tests, {
	name = "catalog-exact-and-no-passive",
	class = "happy",
	run = function(_seed)
		local expected = {
			Predator = { 14, 20, 540 },
			Serpent = { 15, 18, 600 },
			Bulwark = { 6, 18, 840 },
			Brute = { 30, 27, 720 },
			Raptor = { 9, 17, 540 },
			Tracker = { 12, 12, 960 },
			Turtle = { 9, 12, 1080 },
			Scavenger = { 15, 9, 1080 },
			Stalker = { 12, 12, 1080 },
			Swift = { 6, 6, 960 },
		}
		equal(Recipes.ActiveCount, 10, "active count")
		equal(Recipes.PassiveCount, 0, "passive count")
		for _, recipe in Recipes.Catalog do
			local values = expected[recipe.Id]
			truthy(values, `recipe {recipe.Id}`)
			equal(recipe.Kind, "Active", `kind {recipe.Id}`)
			equal(recipe.StartupTicks, values[1], `startup {recipe.Id}`)
			equal(recipe.RecoveryTicks, values[2], `recovery {recipe.Id}`)
			equal(recipe.CooldownTicks, values[3], `cooldown {recipe.Id}`)
		end
		return { catalog = 10, passive = 0 }
	end,
})

table.insert(tests, {
	name = "large-initial-fixed-tick-is-adopted-without-replaying-or-timing-drift",
	class = "happy",
	run = function(_seed)
		local initialFixedTick = 900000
		local model = ActiveAbilityModel.new({ phase = "Phase2" })
		model.resetRound("Phase2", initialFixedTick)
		model.seedPlayer(101, Vector3.zero, 0, 1000, { "Scavenger" })
		model.setHealth(101, 700)
		truthy(model.activate(101, 1, initialFixedTick).ok, "large fixed tick Scavenger accepted")
		model.step(initialFixedTick + 60)
		local snapshot = model.snapshot()
		equal(snapshot.tick, initialFixedTick + 60, "large fixed tick adopted")
		equal(snapshot.players[101].healthUnits, 740, "large fixed tick channel timing")
		equal(
			snapshot.players[101].cooldowns.Scavenger,
			initialFixedTick + 1080,
			"large fixed tick cooldown timing"
		)
		return {
			initialFixedTick = initialFixedTick,
			completionTick = snapshot.tick,
			cooldownTick = snapshot.players[101].cooldowns.Scavenger,
		}
	end,
})

table.insert(tests, {
	name = "all-ten-effects-timing-range-and-cooldown",
	class = "happy",
	run = function(_seed)
		local observations = {}
		for _, recipe in Recipes.Catalog do
			local model = fixture({ recipe.Id })
			if recipe.Id == "Stalker" then
				model.setHealth(202, 390)
			end
			local accepted = model.activate(101, 1, 0)
			truthy(accepted.ok, `activate {recipe.Id}:{tostring(accepted.reason)}`)
			equal(accepted.cooldownTick, recipe.CooldownTicks, `cd {recipe.Id}`)
			local effectTick = if recipe.Id == "Predator" or recipe.Id == "Raptor"
				then recipe.StartupTicks + recipe.Values.durationTicks - 1
				else recipe.StartupTicks
			model.step(effectTick)
			local snapshot = model.snapshot()
			local source = snapshot.players[101]
			local target = snapshot.players[202]
			equal(
				source.actionUntilTick,
				recipe.StartupTicks + recipe.RecoveryTicks,
				`recovery {recipe.Id}`
			)
			if recipe.Id == "Predator" then
				equal(source.position.Z, 18, "Predator distance")
				equal(target.healthUnits, 820, "Predator damage")
			elseif recipe.Id == "Serpent" then
				equal(target.healthUnits, 880, "Serpent damage")
				equal(target.poison.ticksLeft, 4, "Serpent ticks")
			elseif recipe.Id == "Bulwark" then
				equal(source.bulwarkUntilTick, 96, "Bulwark hold")
			elseif recipe.Id == "Brute" then
				equal(target.healthUnits, 840, "Brute damage")
				equal(target.position.Z, 14, "Brute push")
			elseif recipe.Id == "Raptor" then
				equal(source.position.Z, 22, "Raptor distance")
				equal(target.healthUnits, 850, "Raptor damage")
			elseif recipe.Id == "Tracker" then
				equal(target.marks.Tracker.expiryTick, 312, "Tracker mark")
			elseif recipe.Id == "Turtle" then
				equal(source.shield.units, 240, "Turtle shield")
			elseif recipe.Id == "Scavenger" then
				equal(source.channel.ticksLeft, 4, "Scavenger ticks")
			elseif recipe.Id == "Stalker" then
				equal(target.marks.Stalker.expiryTick, 372, "Stalker mark")
			elseif recipe.Id == "Swift" then
				equal(source.speedMultiplier, 1.15, "Swift speed")
				equal(source.dashBonus, 4, "Swift dash")
			end
			table.insert(observations, { id = recipe.Id, events = snapshot.events })
		end
		return observations
	end,
})

table.insert(tests, {
	name = "bulwark-b3-pressure-and-protection",
	class = "failure",
	run = function(_seed)
		local model = fixture({ "Bulwark" })
		truthy(model.activate(101, 1, 0).ok, "bulwark")
		model.step(6)
		equal(model.damage(101, 140, 202, "B3", 7).hpUnits, 42, "140 to 42")
		truthy(model.snapshot().players[101].actionLocked, "B3 lock")
		model.setShield(101, "Turtle", 240, 300)
		model.setDashIFrame(101, 999)
		equal(model.damage(101, 2, 0, "Pressure", 8).hpUnits, 2, "pressure bypass")
		model.setProtection(101, 20)
		equal(model.damage(101, 2, 0, "Pressure", 9).hpUnits, 0, "protection blocks")
		return model.snapshot()
	end,
})

table.insert(tests, {
	name = "shield-greater-only-and-expiry-heal-cancelled",
	class = "failure",
	run = function(_seed)
		local model = fixture({ "Turtle" })
		model.setShield(101, "Turtle", 240, 300)
		local rejected = model.useUtility(101, "GuardShell", 0)
		equal(rejected.reason, "SHIELD_NOT_GREATER", "guard reject")
		equal(model.snapshot().players[101].utilityCooldowns.GuardShell, nil, "no cooldown")
		model.damage(101, 140, 202, "Direct", 1)
		truthy(model.useUtility(101, "GuardShell", 1).ok, "replace")
		model.setHealth(101, 700)
		model.step(300)
		equal(model.snapshot().players[101].healthUnits, 700, "no expiry heal")
		return model.snapshot()
	end,
})

table.insert(tests, {
	name = "poison-strict-dominance-cleanse-smoke",
	class = "failure",
	run = function(_seed)
		local model = fixture()
		truthy(model.applyPoison(202, 101, "Serpent", 20, 4, 60, 0), "serpent")
		equal(model.applyPoison(202, 101, "Stalker", 20, 3, 60, 0), false, "80 rejects 60")
		model.step(120)
		truthy(model.applyPoison(202, 101, "Stalker", 20, 3, 60, 120), "40 replaced by 60")
		model.addMark(202, 101, "Tracker", 300, 120)
		model.addMark(202, 101, "Stalker", 360, 120)
		truthy(model.useUtility(202, "CleanseHerb", 121).ok, "cleanse")
		local clean = model.snapshot().players[202]
		equal(clean.poison, nil, "poison clear")
		equal(next(clean.marks), nil, "marks clear")
		truthy(model.useUtility(202, "SmokeVeil", 122).ok, "smoke")
		equal(model.addMark(202, 101, "Tracker", 300, 301), false, "smoke blocks")
		truthy(model.addMark(202, 101, "Tracker", 300, 302), "smoke ends")
		return model.snapshot()
	end,
})

table.insert(tests, {
	name = "scavenger-damage-cancel-and-cooldown-no-refund",
	class = "failure",
	run = function(_seed)
		local model = fixture({ "Scavenger" })
		model.setHealth(101, 700)
		truthy(model.activate(101, 1, 0).ok, "scavenger")
		model.step(60)
		equal(model.snapshot().players[101].healthUnits, 740, "tick60")
		model.damage(101, 10, 202, "Direct", 61)
		model.step(240)
		local snap = model.snapshot().players[101]
		equal(snap.healthUnits, 730, "channel cancelled")
		equal(snap.cooldowns.Scavenger, 1080, "no refund")
		return snap
	end,
})

table.insert(tests, {
	name = "accepted-only-target-phase-replay-death-transition",
	class = "failure",
	run = function(_seed)
		local model = fixture({ "Tracker", "Stalker" })
		model.setPosition(202, Vector3.new(0, 0, 90), math.pi)
		equal(model.activate(101, 1, 0).reason, "NO_ELIGIBLE_TARGET", "target reject")
		equal(model.snapshot().players[101].cooldowns.Tracker, nil, "no cd")
		model.setPhase("Phase1")
		equal(model.activate(101, 1, 1).reason, "ACTIVE_PHASE_REQUIRED", "phase")
		model.setPhase("Phase2")
		model.setPosition(202, Vector3.new(0, 0, 6), math.pi)
		truthy(model.activate(101, 1, 2).ok, "tracker")
		equal(model.activate(101, 1, 2).reason, "ACTIVE_COOLDOWN", "replay")
		model.die(101, 3)
		equal(model.snapshot().players[101].cooldowns.Tracker, 962, "death cd")
		model.respawn(101, Vector3.zero, 1000, 4)
		model.setPhase("Results")
		equal(model.snapshot().players[101].cooldowns.Tracker, 962, "transition cd")
		model.resetRound("Phase2", 10)
		equal(model.snapshot().players[101].cooldowns.Tracker, nil, "round reset")
		return model.snapshot()
	end,
})

table.insert(tests, {
	name = "accepted-active-mutates-authoritative-combat-health-root-ledger-status",
	class = "happy",
	run = function(_seed)
		local handoffs = {}
		local combat = CombatModel.new({
			seed = 41003,
			phase = "Phase2",
			onScoreHandoff = function(handoff)
				table.insert(handoffs, handoff)
			end,
		})
		combat.seedPlayer(101, Vector3.zero, 0, 1000)
		combat.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, 180)
		local active = ActiveAbilityModel.new({
			phase = "Phase2",
			applyDamage = function(userId, sourceUserId, hpUnits, shieldUnits, source, tick)
				combat.applyExternalDamage(userId, sourceUserId, hpUnits, shieldUnits, source, tick)
			end,
			applyMovement = function(userId, position, yaw, tick)
				combat.applyExternalMovement(userId, position, yaw, tick)
			end,
		})
		active.seedPlayer(101, Vector3.zero, 0, 1000, { "Predator" })
		active.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, 180, {})
		truthy(active.activate(101, 1, 0).ok, "Predator accepted")
		active.step(28)
		local activeState = active.snapshot().players[101]
		combat.setActiveStatus(101, {
			actionUntilTick = activeState.actionUntilTick,
			actionLocked = activeState.actionLocked,
			shield = activeState.shield,
			poison = activeState.poison,
			marks = activeState.marks,
			bulwarkUntilTick = activeState.bulwarkUntilTick,
			smokeUntilTick = activeState.smokeUntilTick,
			dashBonus = activeState.dashBonus,
			cooldowns = activeState.cooldowns,
			speedMultiplier = activeState.speedMultiplier,
		}, 28)
		local snapshot = combat.snapshot()
		equal(snapshot.players[101].position.Z, 18, "authoritative root movement")
		equal(snapshot.players[202].healthUnits, 0, "authoritative health")
		equal(snapshot.players[101].activeStatus.actionUntilTick, 34, "authoritative status")
		equal(snapshot.ledger[202][1].damageUnits, 180, "authoritative ledger")
		equal(snapshot.deaths, 1, "authoritative death")
		equal(#handoffs, 1, "score handoff")
		return snapshot
	end,
})

table.insert(tests, {
	name = "authoritative-scavenger-heal-and-strongest-speed-slow",
	class = "happy",
	run = function(_seed)
		local combat = CombatModel.new({ seed = 41003, phase = "Phase2" })
		combat.seedPlayer(101, Vector3.zero, 0, 1000)
		combat.applyExternalDamage(101, 0, 300, 0, "Fixture", 0)
		local active = ActiveAbilityModel.new({
			phase = "Phase2",
			applyHeal = function(userId, units, source, tick)
				combat.applyExternalHeal(userId, units, source, tick)
			end,
		})
		active.seedPlayer(101, Vector3.zero, 0, 1000, { "Scavenger", "Swift" })
		active.setHealth(101, 700)
		truthy(active.activate(101, 1, 0).ok, "Scavenger accepted")
		active.step(60)
		equal(combat.snapshot().players[101].healthUnits, 740, "authoritative heal")
		active.resetRound("Phase2", 100)
		truthy(active.activate(101, 2, 100).ok, "Swift accepted")
		active.step(106)
		active.setSlow(101, "weak", 0.1, 300, 106)
		active.setSlow(101, "strong", 0.2, 300, 106)
		nearlyEqual(active.speedMultiplier(101), 0.92, 1e-9, "strongest positive and slow")
		truthy(active.useUtility(101, "CleanseHerb", 107).ok, "cleanse")
		active.setSlow(101, "post-cleanse", 0.2, 300, 107)
		equal(active.speedMultiplier(101), 1.035, "cleanse halves new slow")
		return { combat = combat.snapshot(), active = active.snapshot() }
	end,
})

table.insert(tests, {
	name = "fixed-build-duel-ttk-and-dominant-pair-thresholds",
	class = "happy",
	run = function(_seed)
		local studioPlayers = awaitStudioPlayers(2)
		truthy(#studioPlayers >= 2, "fixed-step duels require two Studio players")
		local sourcePlayer = studioPlayers[1]
		local targetPlayer = studioPlayers[2]
		local function basicIntent(sequence: number, tick: number)
			return {
				sequence = sequence,
				action = "Attack",
				state = "Begin",
				clientTick = tick,
				cameraYaw = 0,
				rttMs = 100,
			}
		end
		local basicCombat = CombatModel.new({ seed = 41003, phase = "Phase2" })
		basicCombat.seedPlayer(101, Vector3.zero, 0, 1000)
		basicCombat.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, 1000)
		local sequence = 0
		local lethalTick = 0
		for cycle = 0, 3 do
			local startTick = cycle * Combat.BasicResetTicks[3]
			sequence += 1
			truthy(
				basicCombat.submit(101, basicIntent(sequence, startTick), startTick).ok,
				"fixed duel B1"
			)
			if cycle == 3 then
				lethalTick = startTick + Combat.BasicChain[1].StartupTicks
				basicCombat.step(lethalTick)
				break
			end
			sequence += 1
			truthy(
				basicCombat.submit(101, basicIntent(sequence, startTick + 17), startTick + 17).ok,
				"fixed duel B2"
			)
			sequence += 1
			truthy(
				basicCombat.submit(101, basicIntent(sequence, startTick + 48), startTick + 48).ok,
				"fixed duel B3"
			)
			basicCombat.step(startTick + 78)
		end
		local basicSnapshot = basicCombat.snapshot()
		equal(basicSnapshot.players[202].healthUnits, 0, "fixed 100HP basic duel lethal")
		local baselineTtk = lethalTick / 60
		truthy(baselineTtk >= 8 and baselineTtk <= 12, "fixed-build TTK 8-12s")

		local function runPair(first: string, second: string): number
			local combat = CombatModel.new({ seed = 41003, phase = "Phase2" })
			combat.seedPlayer(101, Vector3.zero, 0, 1000)
			combat.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, 1000)
			local initialHealth = combat.snapshot().players[202].healthUnits
			local thresholdDamage = 0
			if first == "Stalker" then
				truthy(
					combat.applyExternalDamage(202, 0, 610, 0, "DuelStalkerThreshold", 0).ok,
					"pair Stalker threshold"
				)
				thresholdDamage += 610
			end
			local harness = ActiveAbilityService.newTestHarness({
				model = combat,
				modelUserId = function(player)
					return if player == sourcePlayer
						then 101
						elseif player == targetPlayer then 202
						else nil
				end,
				loadout = function(player)
					return if player == sourcePlayer then { first, second } else {}
				end,
				players = { sourcePlayer, targetPlayer },
				seedGeometry = function(player)
					if player == sourcePlayer then
						return Vector3.zero, 0, 16
					end
					return Vector3.new(0, 0, 6), math.pi, 16
				end,
			})
			harness.stepAuthoritative(0)
			truthy(harness.handleIntent(sourcePlayer, 1, 0).ok, `pair first {first}`)
			harness.stepAuthoritative(360)
			truthy(combat.applyExternalMovement(101, Vector3.zero, 0, 360).ok, "pair source reset")
			truthy(
				combat.applyExternalMovement(202, Vector3.new(0, 0, 6), math.pi, 360).ok,
				"pair target reset"
			)
			if second == "Stalker" and combat.snapshot().players[202].healthUnits >= 400 then
				local secondThresholdDamage = combat.snapshot().players[202].healthUnits - 390
				truthy(
					combat.applyExternalDamage(
						202,
						0,
						secondThresholdDamage,
						0,
						"DuelStalkerThreshold",
						360
					).ok,
					"pair second Stalker threshold"
				)
				thresholdDamage += secondThresholdDamage
			end
			truthy(harness.handleIntent(sourcePlayer, 2, 360).ok, `pair second {second}`)
			harness.stepAuthoritative(720)
			local damage = initialHealth
				- combat.snapshot().players[202].healthUnits
				- thresholdDamage
			harness.destroy()
			return damage
		end

		local pairDamage: { [string]: number } = {}
		local maximumPairDamage = 0
		for firstIndex = 1, #Recipes.Catalog - 1 do
			for secondIndex = firstIndex + 1, #Recipes.Catalog do
				local first = Recipes.Catalog[firstIndex].Id
				local second = Recipes.Catalog[secondIndex].Id
				local key = `{first}+{second}`
				local damage = runPair(first, second)
				pairDamage[key] = damage
				maximumPairDamage = math.max(maximumPairDamage, damage)
				equal(runPair(first, second), damage, `repeat {key}`)
			end
		end
		truthy(
			maximumPairDamage < 400,
			"no fixed-step Active pair exceeds documented 40HP threshold"
		)
		return {
			ttkTicks = lethalTick,
			ttkSeconds = baselineTtk,
			pairDamage = pairDamage,
			maximumPairDamage = maximumPairDamage,
		}
	end,
})

table.insert(tests, {
	name = "all-ten-interruption-respawn-and-malformed-boundaries",
	class = "failure",
	run = function(_seed)
		for _, recipe in Recipes.Catalog do
			local model = fixture({ recipe.Id })
			if recipe.Id == "Stalker" then
				model.setHealth(202, 390)
			end
			truthy(model.activate(101, 1, 0).ok, `accept {recipe.Id}`)
			model.die(101, 1)
			local dead = model.snapshot().players[101]
			equal(dead.pending, nil, `death cancels startup {recipe.Id}`)
			equal(dead.cooldowns[recipe.Id], recipe.CooldownTicks, `death keeps cd {recipe.Id}`)
			model.respawn(101, Vector3.zero, 1000, 2)
			local alive = model.snapshot().players[101]
			equal(alive.shield, nil, `respawn shield {recipe.Id}`)
			equal(alive.poison, nil, `respawn poison {recipe.Id}`)
			equal(next(alive.marks), nil, `respawn marks {recipe.Id}`)
		end
		local badLoadout = pcall(function()
			fixture({ "Predator", "Serpent", "Swift" })
		end)
		equal(badLoadout, false, "maximum two Active slots")
		local malformed = fixture({ "Predator" })
		equal(malformed.activate(101, 1, 0 / 0).reason, "ACTIVE_PLAYER_UNAVAILABLE", "NaN")
		equal(malformed.activate(101, 3, 0).reason, "ACTIVE_SLOT_INVALID", "forged slot")
		return { abilities = Recipes.ActiveCount, loadoutRejected = not badLoadout }
	end,
})

table.insert(tests, {
	name = "geometry-los-width-cone-and-bulwark-release",
	class = "failure",
	run = function(_seed)
		local blocked = ActiveAbilityModel.new({
			phase = "Phase2",
			lineOfSight = function()
				return false
			end,
		})
		blocked.seedPlayer(101, Vector3.zero, 0, 1000, { "Tracker" })
		blocked.seedPlayer(202, Vector3.new(0, 0, 6), math.pi, 1000, {})
		equal(blocked.activate(101, 1, 0).reason, "NO_ELIGIBLE_TARGET", "LOS reject")
		local width = fixture({ "Predator" })
		width.setPosition(202, Vector3.new(3, 0, 6), math.pi)
		truthy(width.activate(101, 1, 0).ok, "width accepted miss")
		width.step(14)
		equal(width.snapshot().players[202].healthUnits, 1000, "full width five excludes 3")
		local cone = fixture({ "Serpent" })
		cone.setPosition(202, Vector3.new(6, 0, 1), math.pi)
		truthy(cone.activate(101, 1, 0).ok, "untargeted Serpent accepted")
		cone.step(15)
		equal(cone.snapshot().players[202].healthUnits, 1000, "70 degree cone miss")
		local bulwark = fixture({ "Bulwark" })
		truthy(bulwark.activate(101, 1, 0).ok, "Bulwark begin")
		bulwark.step(30)
		truthy(bulwark.activate(101, 1, 30, "End").ok, "Bulwark release")
		local released = bulwark.snapshot()
		equal(released.players[202].healthUnits, 940, "Bulwark release damage")
		equal(released.players[202].position.Z, 12, "Bulwark release push")
		return released
	end,
})

return { name = "ability_pipeline", tests = tests }
