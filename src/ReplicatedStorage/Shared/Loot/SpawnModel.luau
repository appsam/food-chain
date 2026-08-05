--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Items = require(ReplicatedStorage.Shared.Config.Items)
local Recipes = require(ReplicatedStorage.Shared.Config.Recipes)
local DeterministicRng = require(ReplicatedStorage.Shared.Random.DeterministicRng)
local Types = require(ReplicatedStorage.Shared.Types)

type GlobalPhase = Types.GlobalPhase
type IngredientId = Types.IngredientId
type IngredientGrantRequest = Types.IngredientGrantRequest
type IngredientClaimReceipt = Types.IngredientClaimReceipt
type IngredientCompassPing = Types.IngredientCompassPing

export type Rng = {
	nextUnit: (self: Rng) -> number,
	nextInteger: (self: Rng, minimum: number, maximum: number) -> number,
}
export type Socket = {
	id: string,
	sectorId: string,
	position: Vector3,
	authoredRisk: boolean,
}
export type PlayerPosition = {
	userId: number,
	position: Vector3,
}
export type RoundView = {
	phase: GlobalPhase,
	roundId: number,
	seed: number?,
	rosterUserIds: { number },
	activeRosterUserIds: { number },
}
export type PickupView = {
	id: string,
	ingredientId: IngredientId,
	socketId: string,
	sectorId: string,
	position: Vector3,
	generation: number,
	spawnedAt: number,
	relocatesAt: number,
	roundId: number,
}
export type ClaimResult = {
	ok: boolean,
	reason: string?,
	receipt: IngredientClaimReceipt?,
	cooldownTicks: number?,
	replacementAt: number?,
}
export type CompassResult = {
	ok: boolean,
	reason: string?,
	ping: IngredientCompassPing?,
	retryAt: number?,
}
export type Result = { ok: boolean, reason: string? }
export type Diagnostics = {
	spawned: number,
	claimed: number,
	relocated: number,
	relocationNoAlternative: number,
	replacementsScheduled: number,
	replacementsCompleted: number,
	replacementRetries: number,
	exhaustedSelections: number,
	staleTimers: number,
	staleClaims: number,
	replayedClaims: number,
	rejectedClaims: number,
	grantCallbackErrors: number,
	compassEmitted: number,
	compassThrottled: number,
}
export type Snapshot = {
	phase: GlobalPhase,
	roundId: number,
	roundGeneration: number,
	target: number,
	activeCount: number,
	pickups: { PickupView },
	typeCounts: { [IngredientId]: number },
	sectorCounts: { [string]: number },
	receiptCount: number,
	pendingReplacementCount: number,
	pendingDeficitCount: number,
	pendingReplacementReason: string?,
	nextReplacementRetryAt: number?,
}
export type Options = {
	seed: number,
	sockets: { Socket },
	altarPosition: Vector3?,
	rngFactory: ((number) -> Rng)?,
	onSpawn: ((PickupView) -> ())?,
	onRemove: ((PickupView, string) -> ())?,
	onRelocate: ((PickupView) -> ())?,
	onGrant: ((IngredientGrantRequest, IngredientClaimReceipt) -> ())?,
	onCompass: ((number, IngredientCompassPing) -> ())?,
}
export type Harness = {
	applyRound: (RoundView, number) -> Result,
	setPlayers: ({ PlayerPosition }) -> (),
	step: (number) -> Result,
	claim: (number, string, number, Vector3, number) -> ClaimResult,
	setSelectedRecipe: (number, string?) -> Result,
	requestCompass: (number, number) -> CompassResult,
	snapshot: () -> Snapshot,
	diagnostics: () -> Diagnostics,
}

type MutablePickup = {
	id: string,
	ingredientId: IngredientId,
	socketId: string,
	sectorId: string,
	position: Vector3,
	generation: number,
	spawnedAt: number,
	relocatesAt: number,
	roundId: number,
}
type ReplacementEvent = {
	dueAt: number,
	sequence: number,
	roundId: number,
	roundGeneration: number,
	sourceSocketId: string,
	ingredientId: IngredientId,
	blocked: boolean,
}

local SpawnModel = {}

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function finiteInteger(value: number): boolean
	return finite(value) and value % 1 == 0
end

local function finiteVector(value: Vector3): boolean
	return finite(value.X) and finite(value.Y) and finite(value.Z)
end

local function ingredientId(value: string): IngredientId?
	if value == "Claw" then
		return "Claw"
	elseif value == "Fang" then
		return "Fang"
	elseif value == "Venom" then
		return "Venom"
	elseif value == "Shell" then
		return "Shell"
	elseif value == "Bone" then
		return "Bone"
	elseif value == "Meat" then
		return "Meat"
	elseif value == "Wing" then
		return "Wing"
	elseif value == "Eye" then
		return "Eye"
	elseif value == "Tail" then
		return "Tail"
	elseif value == "Berry" then
		return "Berry"
	end
	return nil
end

local INGREDIENT_IDS: { IngredientId } = {}
local ingredientSeen: { [IngredientId]: boolean } = {}
for _, rawId in Items.IngredientIds do
	local parsed = ingredientId(rawId)
	if parsed == nil or ingredientSeen[parsed] then
		error("SPAWN_INGREDIENT_CATALOG_INVALID")
	end
	ingredientSeen[parsed] = true
	table.insert(INGREDIENT_IDS, parsed)
end
if #INGREDIENT_IDS ~= 10 then
	error("SPAWN_INGREDIENT_COUNT_INVALID")
end
table.freeze(INGREDIENT_IDS)

local RECIPE_INGREDIENTS: { [string]: { IngredientId } } = {}
for _, recipe in Recipes.Catalog do
	local first = ingredientId(recipe.Ingredients[1])
	local second = ingredientId(recipe.Ingredients[2])
	if first == nil or second == nil or RECIPE_INGREDIENTS[recipe.Id] ~= nil then
		error("SPAWN_RECIPE_CATALOG_INVALID")
	end
	RECIPE_INGREDIENTS[recipe.Id] = table.freeze({ first, second })
end
table.freeze(RECIPE_INGREDIENTS)

local function isPhase1(phase: GlobalPhase): boolean
	return phase == "Phase1Opening" or phase == "Phase1Main" or phase == "Phase1Frenzy"
end

local function freezePickup(pickup: MutablePickup): PickupView
	return table.freeze({
		id = pickup.id,
		ingredientId = pickup.ingredientId,
		socketId = pickup.socketId,
		sectorId = pickup.sectorId,
		position = pickup.position,
		generation = pickup.generation,
		spawnedAt = pickup.spawnedAt,
		relocatesAt = pickup.relocatesAt,
		roundId = pickup.roundId,
	})
end

local function defaultRngFactory(seed: number): Rng
	return DeterministicRng.new(seed)
end

function SpawnModel.new(options: Options): Harness
	if not finiteInteger(options.seed) then
		error("SPAWN_SEED_INVALID")
	end
	local sockets: { Socket } = {}
	local socketById: { [string]: Socket } = {}
	for _, source in options.sockets do
		if
			source.id == ""
			or source.sectorId == ""
			or not finiteVector(source.position)
			or socketById[source.id] ~= nil
		then
			error("SPAWN_SOCKET_INVALID")
		end
		local socket = table.freeze({
			id = source.id,
			sectorId = source.sectorId,
			position = source.position,
			authoredRisk = source.authoredRisk == true,
		})
		socketById[socket.id] = socket
		table.insert(sockets, socket)
	end
	table.sort(sockets, function(left: Socket, right: Socket): boolean
		return left.id < right.id
	end)
	local altarPosition = options.altarPosition or Vector3.zero
	if not finiteVector(altarPosition) then
		error("SPAWN_ALTAR_POSITION_INVALID")
	end
	local rngFactory = options.rngFactory or defaultRngFactory
	local rng = rngFactory(options.seed)
	local phase: GlobalPhase = "WAITING_FOR_6"
	local roundId = 0
	local roundGeneration = 0
	local target = 0
	local lastNow = -math.huge
	local activeCount = 0
	local pickupSequence = 0
	local receiptSequence = 0
	local timerSequence = 0
	local typeBag: { IngredientId } = {}
	local typeBagIndex = 1
	local pickupsById: { [string]: MutablePickup } = {}
	local occupiedBySocket: { [string]: string } = {}
	local socketCooldownUntil: { [string]: number } = {}
	local typeCounts: { [IngredientId]: number } = {}
	local replacementEvents: { ReplacementEvent } = {}
	local rosterSet: { [number]: boolean } = {}
	local activeRosterSet: { [number]: boolean } = {}
	local players: { PlayerPosition } = {}
	local playerPositionByUserId: { [number]: Vector3 } = {}
	local selectedRecipeByUserId: { [number]: string } = {}
	local lastCompassAtByUserId: { [number]: number } = {}
	local receiptCount = 0
	local diagnostics: Diagnostics = {
		spawned = 0,
		claimed = 0,
		relocated = 0,
		relocationNoAlternative = 0,
		replacementsScheduled = 0,
		replacementsCompleted = 0,
		replacementRetries = 0,
		exhaustedSelections = 0,
		staleTimers = 0,
		staleClaims = 0,
		replayedClaims = 0,
		rejectedClaims = 0,
		grantCallbackErrors = 0,
		compassEmitted = 0,
		compassThrottled = 0,
	}
	for _, id in INGREDIENT_IDS do
		typeCounts[id] = 0
	end

	local function validateNow(now: number): string?
		if not finite(now) then
			return "SPAWN_TIME_INVALID"
		end
		if now < lastNow then
			return "SPAWN_TIME_REGRESSION"
		end
		lastNow = now
		return nil
	end

	local function refillTypeBag()
		table.clear(typeBag)
		for _, id in INGREDIENT_IDS do
			table.insert(typeBag, id)
		end
		for index = #typeBag, 2, -1 do
			local other = rng:nextInteger(1, index)
			typeBag[index], typeBag[other] = typeBag[other], typeBag[index]
		end
		typeBagIndex = 1
	end

	local function nextBagType(): IngredientId
		if typeBagIndex > #typeBag then
			refillTypeBag()
		end
		local selected = typeBag[typeBagIndex]
		typeBagIndex += 1
		if selected == nil then
			error("SPAWN_TYPE_BAG_EMPTY")
		end
		return selected
	end

	local function chooseIngredient(): IngredientId
		local missing: { [IngredientId]: boolean } = {}
		local missingCount = 0
		for _, id in INGREDIENT_IDS do
			if typeCounts[id] == 0 then
				missing[id] = true
				missingCount += 1
			end
		end
		if missingCount > 0 then
			for _ = 1, #INGREDIENT_IDS do
				local candidate = nextBagType()
				if missing[candidate] then
					return candidate
				end
			end
			for _, id in INGREDIENT_IDS do
				if missing[id] then
					return id
				end
			end
		end
		return nextBagType()
	end

	local function sectorCounts(): { [string]: number }
		local counts: { [string]: number } = {}
		for _, socket in sockets do
			counts[socket.sectorId] = 0
		end
		for _, pickup in pickupsById do
			counts[pickup.sectorId] = (counts[pickup.sectorId] or 0) + 1
		end
		return counts
	end

	local function socketClearsPlayers(socket: Socket): boolean
		for _, player in players do
			if (socket.position - player.position).Magnitude < Items.Spawn.PlayerClearance then
				return false
			end
		end
		return true
	end

	local function eligibleSockets(now: number, excludedSocketId: string?): { Socket }
		local eligible: { Socket } = {}
		for _, socket in sockets do
			local cooldownUntil = socketCooldownUntil[socket.id]
			if
				socket.id ~= excludedSocketId
				and occupiedBySocket[socket.id] == nil
				and (cooldownUntil == nil or now >= cooldownUntil)
				and (
					socket.authoredRisk
					or (
						(socket.position - altarPosition).Magnitude
							>= Items.Spawn.AltarClearance
						and socketClearsPlayers(socket)
					)
				)
			then
				table.insert(eligible, socket)
			end
		end
		return eligible
	end

	local function chooseSocket(now: number, excludedSocketId: string?): Socket?
		local eligible = eligibleSockets(now, excludedSocketId)
		if #eligible == 0 then
			diagnostics.exhaustedSelections += 1
			return nil
		end
		local counts = sectorCounts()
		local minimum = math.huge
		local sectorSet: { [string]: boolean } = {}
		for _, socket in eligible do
			local count = counts[socket.sectorId] or 0
			if count < minimum then
				minimum = count
				table.clear(sectorSet)
				sectorSet[socket.sectorId] = true
			elseif count == minimum then
				sectorSet[socket.sectorId] = true
			end
		end
		local sectors: { string } = {}
		for sectorId in sectorSet do
			table.insert(sectors, sectorId)
		end
		table.sort(sectors)
		local selectedSector = sectors[rng:nextInteger(1, #sectors)]
		local sectorSockets: { Socket } = {}
		for _, socket in eligible do
			if socket.sectorId == selectedSector then
				table.insert(sectorSockets, socket)
			end
		end
		table.sort(sectorSockets, function(left: Socket, right: Socket): boolean
			return left.id < right.id
		end)
		return sectorSockets[rng:nextInteger(1, #sectorSockets)]
	end

	local function spawnPickup(socket: Socket, id: IngredientId, now: number)
		pickupSequence += 1
		local pickup: MutablePickup = {
			id = string.format("R%d-P%04d", roundId, pickupSequence),
			ingredientId = id,
			socketId = socket.id,
			sectorId = socket.sectorId,
			position = socket.position,
			generation = 1,
			spawnedAt = now,
			relocatesAt = now + Items.Spawn.RelocationTicks / 60,
			roundId = roundId,
		}
		pickupsById[pickup.id] = pickup
		occupiedBySocket[socket.id] = pickup.id
		typeCounts[id] += 1
		activeCount += 1
		diagnostics.spawned += 1
		if options.onSpawn ~= nil then
			options.onSpawn(freezePickup(pickup))
		end
	end

	local function fillOne(
		now: number,
		excludedSocketId: string?,
		preferredIngredient: IngredientId?
	): boolean
		if activeCount >= target then
			return false
		end
		local socket = chooseSocket(now, excludedSocketId)
		if socket == nil then
			return false
		end
		spawnPickup(socket, preferredIngredient or chooseIngredient(), now)
		return true
	end

	local function fillSupply(now: number)
		local attempts = 0
		while activeCount < target and attempts < #sockets do
			attempts += 1
			if not fillOne(now, nil, nil) then
				break
			end
		end
	end

	local function ensureTypeFloor(now: number)
		local missing = false
		for _, id in INGREDIENT_IDS do
			if typeCounts[id] == 0 then
				missing = true
				break
			end
		end
		if missing and activeCount < target then
			fillSupply(now)
		end
	end

	local function cleanupPickups(reason: string)
		local ids: { string } = {}
		for pickupId in pickupsById do
			table.insert(ids, pickupId)
		end
		table.sort(ids)
		for _, pickupId in ids do
			local pickup = pickupsById[pickupId]
			if pickup ~= nil and options.onRemove ~= nil then
				options.onRemove(freezePickup(pickup), reason)
			end
		end
		diagnostics.staleTimers += #replacementEvents
		table.clear(pickupsById)
		table.clear(occupiedBySocket)
		table.clear(socketCooldownUntil)
		table.clear(replacementEvents)
		for _, id in INGREDIENT_IDS do
			typeCounts[id] = 0
		end
		activeCount = 0
		target = 0
	end

	local function replaceRoster(view: RoundView)
		table.clear(rosterSet)
		for _, userId in view.rosterUserIds do
			if finiteInteger(userId) and userId ~= 0 then
				rosterSet[userId] = true
			end
		end
		table.clear(activeRosterSet)
		for _, userId in view.activeRosterUserIds do
			if rosterSet[userId] then
				activeRosterSet[userId] = true
			end
		end
	end

	local function applyRound(view: RoundView, now: number): Result
		local timeFailure = validateNow(now)
		if timeFailure ~= nil then
			return { ok = false, reason = timeFailure }
		end
		if not finiteInteger(view.roundId) or view.roundId < 0 then
			return { ok = false, reason = "SPAWN_ROUND_ID_INVALID" }
		end
		replaceRoster(view)
		local wasActive = isPhase1(phase)
		local becomesActive = isPhase1(view.phase)
		local newRound = becomesActive and (not wasActive or view.roundId ~= roundId)
		if newRound then
			cleanupPickups("ROUND_REPLACED")
			roundId = view.roundId
			roundGeneration += 1
			pickupSequence = 0
			timerSequence = 0
			receiptCount = 0
			table.clear(typeBag)
			typeBagIndex = 1
			table.clear(selectedRecipeByUserId)
			table.clear(lastCompassAtByUserId)
			local roundSeed = view.seed or options.seed
			if not finiteInteger(roundSeed) then
				return { ok = false, reason = "SPAWN_ROUND_SEED_INVALID" }
			end
			rng = rngFactory(roundSeed)
			phase = view.phase
			target = math.min(Items.getSpawnTarget(#view.rosterUserIds), #sockets)
			fillSupply(now)
		elseif wasActive and not becomesActive then
			cleanupPickups("PHASE_LOCKED")
			phase = view.phase
		elseif becomesActive then
			phase = view.phase
		else
			phase = view.phase
			roundId = view.roundId
		end
		return { ok = true }
	end

	local function setPlayers(nextPlayers: { PlayerPosition })
		local copied: { PlayerPosition } = {}
		local seen: { [number]: boolean } = {}
		for _, source in nextPlayers do
			if
				not finiteInteger(source.userId)
				or source.userId == 0
				or not finiteVector(source.position)
				or seen[source.userId]
			then
				error("SPAWN_PLAYER_POSITION_INVALID")
			end
			seen[source.userId] = true
			table.insert(copied, { userId = source.userId, position = source.position })
		end
		table.sort(copied, function(left: PlayerPosition, right: PlayerPosition): boolean
			return left.userId < right.userId
		end)
		players = copied
		table.clear(playerPositionByUserId)
		for _, player in players do
			playerPositionByUserId[player.userId] = player.position
		end
	end

	local function processReplacementEvents(now: number)
		table.sort(
			replacementEvents,
			function(left: ReplacementEvent, right: ReplacementEvent): boolean
				if left.dueAt == right.dueAt then
					return left.sequence < right.sequence
				end
				return left.dueAt < right.dueAt
			end
		)
		local retained: { ReplacementEvent } = {}
		for _, event in replacementEvents do
			if event.dueAt > now then
				table.insert(retained, event)
			elseif
				event.roundId ~= roundId
				or event.roundGeneration ~= roundGeneration
				or not isPhase1(phase)
			then
				diagnostics.staleTimers += 1
			else
				if activeCount >= target then
					diagnostics.replacementsCompleted += 1
				else
					local replaced = fillOne(now, event.sourceSocketId, event.ingredientId)
					if not replaced then
						replaced = fillOne(now, nil, event.ingredientId)
					end
					if replaced then
						diagnostics.replacementsCompleted += 1
					else
						event.dueAt = now + Items.Spawn.ExhaustedRetryTicks / 60
						event.blocked = true
						diagnostics.replacementRetries += 1
						table.insert(retained, event)
					end
				end
			end
		end
		replacementEvents = retained
	end

	local function processRelocations(now: number)
		local due: { MutablePickup } = {}
		for _, pickup in pickupsById do
			if pickup.relocatesAt <= now then
				table.insert(due, pickup)
			end
		end
		table.sort(due, function(left: MutablePickup, right: MutablePickup): boolean
			if left.relocatesAt == right.relocatesAt then
				return left.id < right.id
			end
			return left.relocatesAt < right.relocatesAt
		end)
		for _, pickup in due do
			if pickupsById[pickup.id] == pickup and pickup.relocatesAt <= now then
				local previousSocketId = pickup.socketId
				occupiedBySocket[previousSocketId] = nil
				local destination = chooseSocket(now, previousSocketId)
				if destination == nil then
					occupiedBySocket[previousSocketId] = pickup.id
					pickup.relocatesAt = now + Items.Spawn.RelocationTicks / 60
					diagnostics.relocationNoAlternative += 1
				else
					pickup.socketId = destination.id
					pickup.sectorId = destination.sectorId
					pickup.position = destination.position
					pickup.generation += 1
					pickup.spawnedAt = now
					pickup.relocatesAt = now + Items.Spawn.RelocationTicks / 60
					occupiedBySocket[destination.id] = pickup.id
					diagnostics.relocated += 1
					if options.onRelocate ~= nil then
						options.onRelocate(freezePickup(pickup))
					end
				end
			end
		end
	end

	local function advanceDue(now: number)
		if isPhase1(phase) then
			processReplacementEvents(now)
			processRelocations(now)
			ensureTypeFloor(now)
		end
	end

	local function step(now: number): Result
		local timeFailure = validateNow(now)
		if timeFailure ~= nil then
			return { ok = false, reason = timeFailure }
		end
		advanceDue(now)
		return { ok = true }
	end

	local function claim(
		userId: number,
		pickupId: string,
		generation: number,
		claimPosition: Vector3,
		now: number
	): ClaimResult
		local timeFailure = validateNow(now)
		if timeFailure ~= nil then
			diagnostics.rejectedClaims += 1
			return { ok = false, reason = timeFailure }
		end
		advanceDue(now)
		if not finiteInteger(userId) or userId == 0 then
			diagnostics.rejectedClaims += 1
			return { ok = false, reason = "CLAIM_PLAYER_INVALID" }
		end
		if not isPhase1(phase) then
			diagnostics.rejectedClaims += 1
			return { ok = false, reason = "CLAIM_PHASE_LOCKED" }
		end
		if not activeRosterSet[userId] then
			diagnostics.rejectedClaims += 1
			return { ok = false, reason = "CLAIM_PLAYER_NOT_ACTIVE_ROSTER" }
		end
		if pickupId == "" or not finiteInteger(generation) or generation < 1 then
			diagnostics.rejectedClaims += 1
			return { ok = false, reason = "CLAIM_REQUEST_INVALID" }
		end
		local pickup = pickupsById[pickupId]
		if pickup == nil then
			diagnostics.replayedClaims += 1
			return { ok = false, reason = "CLAIM_PICKUP_NOT_ACTIVE" }
		end
		if pickup.generation ~= generation then
			diagnostics.staleClaims += 1
			return { ok = false, reason = "CLAIM_GENERATION_STALE" }
		end
		if
			not finiteVector(claimPosition)
			or (pickup.position - claimPosition).Magnitude > Items.Spawn.ClaimDistance
		then
			diagnostics.rejectedClaims += 1
			return { ok = false, reason = "CLAIM_PROXIMITY_INVALID" }
		end

		local minimumTicks = if phase == "Phase1Frenzy"
			then Items.Spawn.FrenzyRespawnMinTicks
			else Items.Spawn.NormalRespawnMinTicks
		local maximumTicks = if phase == "Phase1Frenzy"
			then Items.Spawn.FrenzyRespawnMaxTicks
			else Items.Spawn.NormalRespawnMaxTicks
		local cooldownTicks = rng:nextInteger(minimumTicks, maximumTicks)
		local replacementAt = now + cooldownTicks / 60
		pickupsById[pickup.id] = nil
		occupiedBySocket[pickup.socketId] = nil
		socketCooldownUntil[pickup.socketId] = replacementAt
		typeCounts[pickup.ingredientId] -= 1
		activeCount -= 1
		timerSequence += 1
		table.insert(replacementEvents, {
			dueAt = replacementAt,
			sequence = timerSequence,
			roundId = roundId,
			roundGeneration = roundGeneration,
			sourceSocketId = pickup.socketId,
			ingredientId = chooseIngredient(),
			blocked = false,
		})
		diagnostics.claimed += 1
		diagnostics.replacementsScheduled += 1
		receiptSequence += 1
		local grant: IngredientGrantRequest = table.freeze({
			receiptId = string.format("R%d-C%06d", roundId, receiptSequence),
			roundId = roundId,
			userId = userId,
			pickupId = pickup.id,
			pickupGeneration = pickup.generation,
			ingredientId = pickup.ingredientId,
			claimedAt = now,
		})
		local receipt: IngredientClaimReceipt = table.freeze({
			sequence = receiptSequence,
			grant = grant,
		})
		receiptCount += 1
		if options.onRemove ~= nil then
			options.onRemove(freezePickup(pickup), "CLAIMED")
		end
		if options.onGrant ~= nil then
			local callbackOk, callbackError = pcall(options.onGrant, grant, receipt)
			if not callbackOk then
				diagnostics.grantCallbackErrors += 1
				warn("SPAWN_GRANT_CALLBACK_ERROR:" .. tostring(callbackError))
			end
		end
		ensureTypeFloor(now)
		return {
			ok = true,
			receipt = receipt,
			cooldownTicks = cooldownTicks,
			replacementAt = replacementAt,
		}
	end

	local function setSelectedRecipe(userId: number, recipeId: string?): Result
		if not finiteInteger(userId) or userId == 0 or not rosterSet[userId] then
			return { ok = false, reason = "COMPASS_PLAYER_NOT_ROSTERED" }
		end
		if recipeId == nil then
			selectedRecipeByUserId[userId] = nil
			lastCompassAtByUserId[userId] = nil
			return { ok = true }
		end
		if recipeId == "" or RECIPE_INGREDIENTS[recipeId] == nil then
			return { ok = false, reason = "COMPASS_RECIPE_INVALID" }
		end
		selectedRecipeByUserId[userId] = recipeId
		lastCompassAtByUserId[userId] = nil
		return { ok = true }
	end

	local function requestCompass(userId: number, now: number): CompassResult
		local timeFailure = validateNow(now)
		if timeFailure ~= nil then
			return { ok = false, reason = timeFailure }
		end
		advanceDue(now)
		if not isPhase1(phase) then
			return { ok = false, reason = "COMPASS_PHASE_LOCKED" }
		end
		if not finiteInteger(userId) or userId == 0 or not activeRosterSet[userId] then
			return { ok = false, reason = "COMPASS_PLAYER_NOT_ACTIVE_ROSTER" }
		end
		local recipeId = selectedRecipeByUserId[userId]
		local required = if recipeId == nil then nil else RECIPE_INGREDIENTS[recipeId]
		if required == nil then
			return { ok = false, reason = "COMPASS_RECIPE_NOT_SELECTED" }
		end
		local origin = playerPositionByUserId[userId]
		if origin == nil then
			return { ok = false, reason = "COMPASS_POSITION_UNAVAILABLE" }
		end
		local intervalTicks = if phase == "Phase1Frenzy"
			then Items.Spawn.CompassFrenzyTicks
			else Items.Spawn.CompassNormalTicks
		local interval = intervalTicks / 60
		local lastAt = lastCompassAtByUserId[userId]
		if lastAt ~= nil and now - lastAt < interval then
			diagnostics.compassThrottled += 1
			return { ok = false, reason = "COMPASS_THROTTLED", retryAt = lastAt + interval }
		end
		lastCompassAtByUserId[userId] = now
		local nearest: MutablePickup? = nil
		local nearestDistance = math.huge
		for _, pickup in pickupsById do
			if pickup.ingredientId == required[1] or pickup.ingredientId == required[2] then
				local distance = (pickup.position - origin).Magnitude
				if
					distance < nearestDistance
					or (distance == nearestDistance and nearest ~= nil and pickup.id < nearest.id)
				then
					nearest = pickup
					nearestDistance = distance
				end
			end
		end
		if nearest == nil then
			return { ok = false, reason = "COMPASS_REQUIRED_INGREDIENT_ABSENT" }
		end
		local ping: IngredientCompassPing = table.freeze({
			roundId = roundId,
			pickupId = nearest.id,
			pickupGeneration = nearest.generation,
			ingredientId = nearest.ingredientId,
			position = nearest.position,
			distance = nearestDistance,
			emittedAt = now,
		})
		diagnostics.compassEmitted += 1
		if options.onCompass ~= nil then
			options.onCompass(userId, ping)
		end
		return { ok = true, ping = ping }
	end

	local function snapshot(): Snapshot
		local pickupIds: { string } = {}
		for pickupId in pickupsById do
			table.insert(pickupIds, pickupId)
		end
		table.sort(pickupIds)
		local pickupViews: { PickupView } = {}
		for _, pickupId in pickupIds do
			local pickup = pickupsById[pickupId]
			if pickup ~= nil then
				table.insert(pickupViews, freezePickup(pickup))
			end
		end
		local copiedTypeCounts: { [IngredientId]: number } = {}
		for _, id in INGREDIENT_IDS do
			copiedTypeCounts[id] = typeCounts[id]
		end
		local copiedSectorCounts = table.clone(sectorCounts())
		local nextReplacementRetryAt = nil
		local hasBlockedReplacement = false
		for _, event in replacementEvents do
			if nextReplacementRetryAt == nil or event.dueAt < nextReplacementRetryAt then
				nextReplacementRetryAt = event.dueAt
			end
			if event.blocked then
				hasBlockedReplacement = true
			end
		end
		return table.freeze({
			phase = phase,
			roundId = roundId,
			roundGeneration = roundGeneration,
			target = target,
			activeCount = activeCount,
			pickups = table.freeze(pickupViews),
			typeCounts = table.freeze(copiedTypeCounts),
			sectorCounts = table.freeze(copiedSectorCounts),
			receiptCount = receiptCount,
			pendingReplacementCount = #replacementEvents,
			pendingDeficitCount = math.max(0, target - activeCount),
			pendingReplacementReason = if #replacementEvents == 0
				then nil
				else if hasBlockedReplacement then "NO_ELIGIBLE_SOCKET" else "COOLDOWN",
			nextReplacementRetryAt = nextReplacementRetryAt,
		})
	end

	local function diagnosticsSnapshot(): Diagnostics
		return {
			spawned = diagnostics.spawned,
			claimed = diagnostics.claimed,
			relocated = diagnostics.relocated,
			relocationNoAlternative = diagnostics.relocationNoAlternative,
			replacementsScheduled = diagnostics.replacementsScheduled,
			replacementsCompleted = diagnostics.replacementsCompleted,
			replacementRetries = diagnostics.replacementRetries,
			exhaustedSelections = diagnostics.exhaustedSelections,
			staleTimers = diagnostics.staleTimers,
			staleClaims = diagnostics.staleClaims,
			replayedClaims = diagnostics.replayedClaims,
			rejectedClaims = diagnostics.rejectedClaims,
			grantCallbackErrors = diagnostics.grantCallbackErrors,
			compassEmitted = diagnostics.compassEmitted,
			compassThrottled = diagnostics.compassThrottled,
		}
	end

	return {
		applyRound = applyRound,
		setPlayers = setPlayers,
		step = step,
		claim = claim,
		setSelectedRecipe = setSelectedRecipe,
		requestCompass = requestCompass,
		snapshot = snapshot,
		diagnostics = diagnosticsSnapshot,
	}
end

return table.freeze(SpawnModel)
