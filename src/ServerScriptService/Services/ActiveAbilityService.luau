--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StudioTestService = game:GetService("StudioTestService")

local ActiveAbilityModel = require(ReplicatedStorage.Shared.Combat.ActiveAbilityModel)
local CombatModelModule = require(ReplicatedStorage.Shared.Combat.CombatModel)
local InventoryService = require(script.Parent.InventoryService)
local RoundService = require(script.Parent.RoundService)

type Model = typeof(ActiveAbilityModel.new({ phase = "Lobby" }))
type ActiveStatus = CombatModelModule.ActiveStatus
type CombatSnapshot = CombatModelModule.Snapshot
type CombatModel = {
	snapshot: () -> CombatSnapshot,
	canApplyExternalDamage: (number, number, string, number) -> boolean,
	applyExternalDamage: (number, number, number, number, string, number) -> { ok: boolean },
	applyExternalHeal: (number, number, string, number) -> { ok: boolean },
	applyExternalMovement: (number, Vector3, number, number) -> { ok: boolean },
	setActiveStatus: (number, ActiveStatus, number) -> { ok: boolean },
}
type Authority = { model: CombatModel, modelUserId: (Player) -> number? }
type RuntimeDependencies = {
	players: () -> { Player },
	loadout: (Player) -> { string },
	seedGeometry: (Player) -> (Vector3?, number?, number?),
}
type Runtime = {
	model: Model,
	seeded: { [number]: boolean },
	playersByModelUserId: { [number]: Player },
	baseWalkSpeeds: { [number]: number },
	authority: Authority?,
	authoritativeEvents: { { [string]: unknown } },
	dependencies: RuntimeDependencies,
	roundDisconnect: () -> (),
	connections: { RBXScriptConnection },
}

export type TestRuntimeDependencies = {
	model: CombatModel,
	modelUserId: (Player) -> number?,
	loadout: (Player) -> { string },
	players: { Player },
	seedGeometry: (Player) -> (Vector3, number, number),
}
export type TestHarness = {
	handleIntent: (Player, number, number, string?) -> ActiveAbilityModel.Result,
	resolveCombatDamage: (
		number,
		number,
		number,
		string,
		number
	) -> { hpUnits: number, shieldUnits: number },
	stepAuthoritative: (number) -> (),
	setPhase: (ActiveAbilityModel.Phase) -> (),
	resetRound: (ActiveAbilityModel.Phase, number) -> (),
	getSnapshot: () -> { [string]: unknown },
	destroy: () -> (),
}

local ActiveAbilityService = {}
local activeRuntime: Runtime? = nil
local AnalyticsRuntime = require(script.Parent.AnalyticsRuntime)

local function exactTodo14StudioArgs(): { string }?
	local args: unknown = StudioTestService:GetTestArgs()
	if not RunService:IsStudio() or type(args) ~= "string" then
		return nil
	end
	local parts = string.split(args, ":")
	local mode = parts[3]
	local bytes = tonumber(parts[9])
	local bindingModule = ReplicatedStorage:FindFirstChild("BootstrapBuildBinding")
	if
		#parts ~= 10
		or parts[1] ~= "todo14"
		or parts[2] ~= "ability_pipeline"
		or (mode ~= "happy" and mode ~= "failure")
		or parts[5] ~= ""
		or parts[6] == nil
		or not string.match(parts[6], "^[0-9a-f]+$")
		or #parts[6] ~= 40
		or parts[7] == nil
		or not string.match(parts[7], "^[0-9a-f]+$")
		or #parts[7] ~= 40
		or parts[8] == nil
		or not string.match(parts[8], "^[0-9a-f]+$")
		or #parts[8] ~= 64
		or bytes == nil
		or bytes <= 0
		or bytes % 1 ~= 0
		or parts[10] ~= table.concat({ parts[6], parts[7], parts[8], parts[9] }, ".")
		or bindingModule == nil
		or not bindingModule:IsA("ModuleScript")
	then
		return nil
	end
	local bindingOk, binding = pcall(require, bindingModule)
	if
		not bindingOk
		or type(binding) ~= "table"
		or binding.schemaVersion ~= 2
		or binding.projectName ~= "FoodChain"
		or binding.sourcesClean ~= true
		or binding.commitSha ~= parts[6]
		or binding.treeSha ~= parts[7]
	then
		return nil
	end
	return parts
end

local function phaseFromRound(value: string): ActiveAbilityModel.Phase
	if value == "Phase2" then
		return "Phase2"
	end
	if string.sub(value, 1, 6) == "Phase1" then
		return "Phase1"
	end
	if value == "Results" then
		return "Results"
	end
	return "Lobby"
end

local function rootAndHumanoid(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	if character == nil then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root ~= nil and root:IsA("BasePart") then root else nil,
		character:FindFirstChildOfClass("Humanoid")
end

local productionDependencies: RuntimeDependencies = {
	players = function(): { Player }
		return Players:GetPlayers()
	end,
	loadout = function(player: Player): { string }
		if exactTodo14StudioArgs() ~= nil then
			return { "Predator" }
		end
		return InventoryService.getActiveLoadout(player.UserId)
	end,
	seedGeometry = function(player: Player): (Vector3?, number?, number?)
		local root, humanoid = rootAndHumanoid(player)
		if root == nil or humanoid == nil then
			return nil, nil, nil
		end
		return root.Position,
			math.atan2(root.CFrame.LookVector.X, root.CFrame.LookVector.Z),
			humanoid.WalkSpeed
	end,
}

local function modelUserId(runtime: Runtime, player: Player): number?
	local authority = runtime.authority
	return if authority == nil then nil else authority.modelUserId(player)
end

local function ensurePlayer(runtime: Runtime, player: Player): number?
	local userId = modelUserId(runtime, player)
	if userId == nil then
		return nil
	end
	if runtime.seeded[userId] then
		return userId
	end
	local position, yaw, walkSpeed = runtime.dependencies.seedGeometry(player)
	if position == nil or yaw == nil or walkSpeed == nil then
		return nil
	end
	local authority = runtime.authority
	if authority == nil then
		return nil
	end
	local combatPlayer = authority.model.snapshot().players[userId]
	if combatPlayer == nil then
		return nil
	end
	local healthUnits = combatPlayer.healthUnits
	if type(healthUnits) ~= "number" then
		return nil
	end
	runtime.model.seedPlayer(
		userId,
		position,
		yaw,
		math.max(1, healthUnits),
		runtime.dependencies.loadout(player)
	)
	runtime.seeded[userId] = true
	runtime.playersByModelUserId[userId] = player
	runtime.baseWalkSpeeds[userId] = walkSpeed
	return userId
end

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function nonNegativeInteger(value: number): boolean
	return finite(value) and value >= 0 and value % 1 == 0
end

local function activeStatus(playerState: { [string]: unknown }): ActiveStatus?
	local actionUntilTick = playerState.actionUntilTick
	local actionLocked = playerState.actionLocked
	local bulwarkUntilTick = playerState.bulwarkUntilTick
	local smokeUntilTick = playerState.smokeUntilTick
	local dashBonus = playerState.dashBonus
	local speedMultiplier = playerState.speedMultiplier
	local rawCooldowns = playerState.cooldowns
	local rawMarks = playerState.marks
	if
		type(actionUntilTick) ~= "number"
		or not nonNegativeInteger(actionUntilTick)
		or type(actionLocked) ~= "boolean"
		or type(bulwarkUntilTick) ~= "number"
		or not nonNegativeInteger(bulwarkUntilTick)
		or type(smokeUntilTick) ~= "number"
		or not nonNegativeInteger(smokeUntilTick)
		or type(dashBonus) ~= "number"
		or not finite(dashBonus)
		or dashBonus < 0
		or type(speedMultiplier) ~= "number"
		or not finite(speedMultiplier)
		or speedMultiplier < 0
		or type(rawCooldowns) ~= "table"
		or type(rawMarks) ~= "table"
	then
		return nil
	end
	local cooldowns: { [string]: number } = {}
	for id, deadline in rawCooldowns do
		if
			type(id) ~= "string"
			or id == ""
			or type(deadline) ~= "number"
			or not nonNegativeInteger(deadline)
		then
			return nil
		end
		cooldowns[id] = deadline
	end
	local marks: { [string]: CombatModelModule.ActiveMark } = {}
	for id, rawMark in rawMarks do
		if type(id) ~= "string" or id == "" or type(rawMark) ~= "table" then
			return nil
		end
		local sourceUserId = rawMark.sourceUserId
		local kind = rawMark.kind
		local expiryTick = rawMark.expiryTick
		if
			type(sourceUserId) ~= "number"
			or not nonNegativeInteger(sourceUserId)
			or sourceUserId == 0
			or type(kind) ~= "string"
			or kind == ""
			or type(expiryTick) ~= "number"
			or not nonNegativeInteger(expiryTick)
		then
			return nil
		end
		marks[id] = { sourceUserId = sourceUserId, kind = kind, expiryTick = expiryTick }
	end
	local shield: CombatModelModule.ActiveShield? = nil
	local rawShield = playerState.shield
	if rawShield ~= nil then
		if type(rawShield) ~= "table" then
			return nil
		end
		local kind = rawShield.kind
		local units = rawShield.units
		local expiryTick = rawShield.expiryTick
		local expiryHealUnits = rawShield.expiryHealUnits
		if
			type(kind) ~= "string"
			or kind == ""
			or type(units) ~= "number"
			or not nonNegativeInteger(units)
			or type(expiryTick) ~= "number"
			or not nonNegativeInteger(expiryTick)
			or type(expiryHealUnits) ~= "number"
			or not nonNegativeInteger(expiryHealUnits)
		then
			return nil
		end
		shield = {
			kind = kind,
			units = units,
			expiryTick = expiryTick,
			expiryHealUnits = expiryHealUnits,
		}
	end
	local poison: CombatModelModule.ActivePoison? = nil
	local rawPoison = playerState.poison
	if rawPoison ~= nil then
		if type(rawPoison) ~= "table" then
			return nil
		end
		local sourceUserId = rawPoison.sourceUserId
		local kind = rawPoison.kind
		local damageUnits = rawPoison.damageUnits
		local ticksLeft = rawPoison.ticksLeft
		local intervalTicks = rawPoison.intervalTicks
		local nextTick = rawPoison.nextTick
		if
			type(sourceUserId) ~= "number"
			or not nonNegativeInteger(sourceUserId)
			or sourceUserId == 0
			or type(kind) ~= "string"
			or kind == ""
			or type(damageUnits) ~= "number"
			or not nonNegativeInteger(damageUnits)
			or type(ticksLeft) ~= "number"
			or not nonNegativeInteger(ticksLeft)
			or type(intervalTicks) ~= "number"
			or not nonNegativeInteger(intervalTicks)
			or type(nextTick) ~= "number"
			or not nonNegativeInteger(nextTick)
		then
			return nil
		end
		poison = {
			sourceUserId = sourceUserId,
			kind = kind,
			damageUnits = damageUnits,
			ticksLeft = ticksLeft,
			intervalTicks = intervalTicks,
			nextTick = nextTick,
		}
	end
	return {
		actionUntilTick = actionUntilTick,
		actionLocked = actionLocked,
		shield = shield,
		poison = poison,
		marks = marks,
		bulwarkUntilTick = bulwarkUntilTick,
		smokeUntilTick = smokeUntilTick,
		dashBonus = dashBonus,
		speedMultiplier = speedMultiplier,
		cooldowns = cooldowns,
	}
end

local function syncFromCombat(runtime: Runtime)
	local authority = runtime.authority
	if authority == nil then
		return
	end
	local snapshot = authority.model.snapshot()
	for userId in runtime.seeded do
		local combatPlayer = snapshot.players[userId]
		if combatPlayer ~= nil then
			runtime.model.syncFromCombat(
				userId,
				combatPlayer.position,
				combatPlayer.yaw,
				combatPlayer.healthUnits,
				combatPlayer.maxHealthUnits,
				combatPlayer.alive,
				combatPlayer.dashIFrameEndTick,
				combatPlayer.spawnProtectionEndTick
			)
		end
	end
end

function ActiveAbilityService.bindCombatAuthority(model: CombatModel, resolver: (Player) -> number?)
	local runtime = assert(activeRuntime, "ACTIVE_SERVICE_NOT_STARTED")
	runtime.authority = { model = model, modelUserId = resolver }
end

local function handleIntent(
	runtime: Runtime,
	player: Player,
	slot: number,
	nowTick: number,
	inputState: string?
): ActiveAbilityModel.Result
	local userId = ensurePlayer(runtime, player)
	if userId == nil then
		return { ok = false, reason = "ACTIVE_CHARACTER_UNAVAILABLE" }
	end
	syncFromCombat(runtime)
	local result = runtime.model.activate(userId, slot, nowTick, inputState)
	if result.ok and runtime.authority ~= nil then
		local state = runtime.model.snapshot().players[userId]
		local status = if state == nil then nil else activeStatus(state)
		if status == nil then
			return { ok = false, reason = "ACTIVE_STATUS_INVALID" }
		end
		local written = runtime.authority.model.setActiveStatus(userId, status, nowTick)
		if not written.ok then
			return { ok = false, reason = "ACTIVE_STATUS_REJECTED" }
		end
	end
	return result
end

local function resolveCombatDamage(
	runtime: Runtime,
	targetUserId: number,
	attackerUserId: number,
	rawUnits: number,
	source: string,
	nowTick: number
): { hpUnits: number, shieldUnits: number }
	if not runtime.seeded[targetUserId] then
		return { hpUnits = rawUnits, shieldUnits = 0 }
	end
	syncFromCombat(runtime)
	return runtime.model.resolveCombatDamage(
		targetUserId,
		rawUnits,
		attackerUserId,
		source,
		nowTick
	)
end

local function stepAuthoritative(runtime: Runtime, fixedTick: number)
	if runtime.authority == nil then
		return
	end
	for _, player in runtime.dependencies.players() do
		ensurePlayer(runtime, player)
	end
	syncFromCombat(runtime)
	runtime.model.step(fixedTick)
	local snapshot = runtime.model.snapshot()
	for userId in runtime.seeded do
		local state = snapshot.players[userId]
		if state ~= nil then
			local status = activeStatus(state)
			if status == nil then
				continue
			end
			local written = runtime.authority.model.setActiveStatus(userId, status, fixedTick)
			if not written.ok then
				continue
			end
			local player = runtime.playersByModelUserId[userId]
			local humanoid: Humanoid? = nil
			if player ~= nil then
				local _, foundHumanoid = rootAndHumanoid(player)
				humanoid = foundHumanoid
			end
			if humanoid ~= nil then
				local base = runtime.baseWalkSpeeds[userId] or humanoid.WalkSpeed
				humanoid.WalkSpeed = base * status.speedMultiplier
			end
		end
	end
end

local function createRuntime(
	phase: ActiveAbilityModel.Phase,
	dependencies: RuntimeDependencies
): Runtime
	local runtime: Runtime
	runtime = {
		model = ActiveAbilityModel.new({
			phase = phase,
			admitDamage = function(userId, sourceUserId, source, tick)
				local authority = runtime.authority
				return authority == nil
					or authority.model.canApplyExternalDamage(userId, sourceUserId, source, tick)
			end,
			applyDamage = function(userId, sourceUserId, hpUnits, shieldUnits, source, tick)
				local authority = runtime.authority
				if authority ~= nil then
					authority.model.applyExternalDamage(
						userId,
						sourceUserId,
						hpUnits,
						shieldUnits,
						source,
						tick
					)
					table.insert(runtime.authoritativeEvents, {
						kind = "damage",
						tick = tick,
						targetUserId = userId,
						sourceUserId = sourceUserId,
						hpUnits = hpUnits,
						shieldUnits = shieldUnits,
						source = source,
					})
				end
			end,
			applyHeal = function(userId, units, source, tick)
				local authority = runtime.authority
				if authority ~= nil then
					authority.model.applyExternalHeal(userId, units, source, tick)
					table.insert(runtime.authoritativeEvents, {
						kind = "heal",
						tick = tick,
						userId = userId,
						units = units,
						source = source,
					})
				end
			end,
			applyMovement = function(userId, position, yaw, tick)
				local authority = runtime.authority
				if authority ~= nil then
					authority.model.applyExternalMovement(userId, position, yaw, tick)
					table.insert(runtime.authoritativeEvents, {
						kind = "movement",
						tick = tick,
						userId = userId,
						position = position,
					})
				end
			end,
		}),
		seeded = {},
		playersByModelUserId = {},
		baseWalkSpeeds = {},
		authority = nil,
		authoritativeEvents = {},
		dependencies = dependencies,
		roundDisconnect = function() end,
		connections = {},
	}
	return runtime
end

function ActiveAbilityService.newTestHarness(dependencies: TestRuntimeDependencies): TestHarness
	local runtime = createRuntime("Phase2", {
		players = function(): { Player }
			return table.clone(dependencies.players)
		end,
		loadout = dependencies.loadout,
		seedGeometry = dependencies.seedGeometry,
	})
	runtime.authority = {
		model = dependencies.model,
		modelUserId = dependencies.modelUserId,
	}
	local destroyed = false
	local function assertOpen()
		assert(not destroyed, "ACTIVE_TEST_HARNESS_DESTROYED")
	end
	return table.freeze({
		handleIntent = function(player, slot, nowTick, inputState)
			assertOpen()
			return handleIntent(runtime, player, slot, nowTick, inputState)
		end,
		resolveCombatDamage = function(targetUserId, attackerUserId, rawUnits, source, nowTick)
			assertOpen()
			return resolveCombatDamage(
				runtime,
				targetUserId,
				attackerUserId,
				rawUnits,
				source,
				nowTick
			)
		end,
		stepAuthoritative = function(fixedTick)
			assertOpen()
			stepAuthoritative(runtime, fixedTick)
		end,
		setPhase = function(nextPhase)
			assertOpen()
			runtime.model.setPhase(nextPhase)
		end,
		resetRound = function(nextPhase, nowTick)
			assertOpen()
			runtime.model.resetRound(nextPhase, nowTick)
			stepAuthoritative(runtime, nowTick)
		end,
		getSnapshot = function()
			assertOpen()
			local snapshot = runtime.model.snapshot()
			snapshot.authoritativeEvents = table.clone(runtime.authoritativeEvents)
			return snapshot
		end,
		destroy = function()
			if destroyed then
				return
			end
			destroyed = true
			runtime.authority = nil
			table.clear(runtime.seeded)
			table.clear(runtime.playersByModelUserId)
			table.clear(runtime.baseWalkSpeeds)
			table.clear(runtime.authoritativeEvents)
		end,
	})
end

function ActiveAbilityService.handleIntent(
	player: Player,
	slot: number,
	nowTick: number,
	inputState: string?
): ActiveAbilityModel.Result
	local runtime = activeRuntime
	if runtime == nil then
		return { ok = false, reason = "ACTIVE_CHARACTER_UNAVAILABLE" }
	end
	return handleIntent(runtime, player, slot, nowTick, inputState)
end

function ActiveAbilityService.handleUtility(
	player: Player,
	nowTick: number
): ActiveAbilityModel.Result
	local runtime = activeRuntime
	if runtime == nil then
		return { ok = false, reason = "ACTIVE_CHARACTER_UNAVAILABLE" }
	end
	local userId = ensurePlayer(runtime, player)
	local utilityId = InventoryService.getUtilityLoadout(player.UserId)
	if userId == nil or utilityId == nil then
		return { ok = false, reason = "UTILITY_NOT_EQUIPPED" }
	end
	local result = runtime.model.useUtility(userId, utilityId, nowTick)
	AnalyticsRuntime.recordForPlayer(player, "combat_utility", {
		utility = utilityId,
		damageBucket = 0,
		outcome = if result.ok then "accepted" else "rejected",
	})
	return result
end

function ActiveAbilityService.resolveCombatDamage(
	targetUserId: number,
	attackerUserId: number,
	rawUnits: number,
	source: string,
	nowTick: number
): { hpUnits: number, shieldUnits: number }
	local runtime = activeRuntime
	if runtime == nil then
		return { hpUnits = rawUnits, shieldUnits = 0 }
	end
	return resolveCombatDamage(runtime, targetUserId, attackerUserId, rawUnits, source, nowTick)
end

function ActiveAbilityService.stepAuthoritative(fixedTick: number)
	local runtime = activeRuntime
	if runtime ~= nil then
		stepAuthoritative(runtime, fixedTick)
	end
end

function ActiveAbilityService.start()
	if activeRuntime ~= nil then
		return
	end
	local todo14Studio = exactTodo14StudioArgs() ~= nil
	local runtime =
		createRuntime(if todo14Studio then "Phase2" else "Lobby", productionDependencies)
	if todo14Studio then
		runtime.model.resetRound("Phase2", RoundService.getFixedTick())
	end
	activeRuntime = runtime
	runtime.roundDisconnect = RoundService.observe(function(snapshot)
		if todo14Studio then
			runtime.model.setPhase("Phase2")
			return
		end
		local nextPhase = phaseFromRound(snapshot.phase)
		if snapshot.phase == "WAITING_FOR_6" then
			runtime.model.resetRound(nextPhase, RoundService.getFixedTick())
			table.clear(runtime.seeded)
			table.clear(runtime.playersByModelUserId)
			table.clear(runtime.baseWalkSpeeds)
			table.clear(runtime.authoritativeEvents)
		else
			runtime.model.setPhase(nextPhase)
		end
	end)
	table.insert(
		runtime.connections,
		Players.PlayerRemoving:Connect(function(player)
			local userId = modelUserId(runtime, player)
			if userId ~= nil and runtime.seeded[userId] then
				runtime.model.die(userId, RoundService.getFixedTick())
				runtime.seeded[userId] = nil
				runtime.playersByModelUserId[userId] = nil
				runtime.baseWalkSpeeds[userId] = nil
			end
		end)
	)
end

function ActiveAbilityService.stop()
	local runtime = activeRuntime
	activeRuntime = nil
	if runtime == nil then
		return
	end
	runtime.roundDisconnect()
	for _, connection in runtime.connections do
		connection:Disconnect()
	end
	for userId, player in runtime.playersByModelUserId do
		local _, humanoid = rootAndHumanoid(player)
		if humanoid ~= nil then
			humanoid.WalkSpeed = runtime.baseWalkSpeeds[userId] or humanoid.WalkSpeed
		end
	end
end

function ActiveAbilityService.getSnapshotForStudioTests()
	local runtime = activeRuntime
	if runtime == nil then
		return nil
	end
	local snapshot = runtime.model.snapshot()
	snapshot.authoritativeEvents = table.clone(runtime.authoritativeEvents)
	return snapshot
end

return table.freeze(ActiveAbilityService)
