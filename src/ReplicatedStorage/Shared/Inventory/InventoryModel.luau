--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Items = require(ReplicatedStorage.Shared.Config.Items)
local Types = require(ReplicatedStorage.Shared.Types)

type IngredientId = Types.IngredientId
type RecipeId = Types.RecipeId
type GlobalPhase = Types.GlobalPhase

export type RawItem = {
	itemId: string,
	ingredientId: IngredientId,
	state: "Bag" | "ReservedForCraft",
	version: number,
	sealedUntil: number?,
}
export type GadgetRawRef = {
	userId: number,
	slotId: number,
	slotVersion: number,
	itemId: string,
	itemVersion: number,
	state: "Bag" | "ReservedForCraft",
	sealedUntil: number?,
}
export type GadgetTransferRef = {
	source: GadgetRawRef,
	destinationSlotId: number,
	destinationSlotVersion: number,
}
export type SlotView = {
	slotId: number,
	version: number,
	item: RawItem?,
}
export type PickupRef = {
	pickupId: string,
	pickupVersion: number,
	pickupGeneration: number,
	ingredientId: IngredientId,
}
export type PickupOffer = {
	pickupId: string,
	pickupVersion: number,
	pickupGeneration: number,
	expiresAt: number,
	slotVersions: { number },
	serverSequence: number,
}
export type DropView = {
	pickupId: string,
	pickupVersion: number,
	pickupGeneration: number,
	ingredientId: IngredientId,
	reservedUserId: number,
	reservedUntil: number,
	expiresAt: number,
	state: "World" | "Relocating",
}
export type PendingChoice = {
	recipeId: RecipeId,
	expiresAt: number,
	version: number,
}
export type PlayerSnapshot = {
	userId: number,
	roundId: number,
	serverSequence: number,
	slots: { SlotView },
	active: { RecipeId? },
	pendingChoice: PendingChoice?,
	offer: PickupOffer?,
	gadgetType: string?,
	gadgetStock: number,
	utilityType: string?,
	convertedCoins: number,
}
export type Snapshot = {
	roundId: number,
	phase: GlobalPhase,
	players: { PlayerSnapshot },
	drops: { DropView },
	consumedItemIds: { string },
	destroyedCombinationCount: number,
	destroyedCombinationLog: { string },
}
export type Result = {
	ok: boolean,
	reason: string?,
	serverSequence: number?,
	offer: PickupOffer?,
	slotId: number?,
	drop: DropView?,
	convertedCoins: number?,
	itemId: string?,
}
export type PickupRequest = PickupRef & {
	userId: number,
	roundId: number,
	nonce: string,
	clientSequence: number,
	now: number,
}
export type ConfirmRequest = PickupRequest & {
	offerSequence: number,
	selectedSlotId: number,
	selectedSlotVersion: number,
	expectedSlotVersions: { number },
}
export type CraftReservation = {
	reservationId: string,
	userId: number,
	roundId: number,
	firstSlotId: number,
	secondSlotId: number,
	firstItemId: string,
	secondItemId: string,
	firstVersion: number,
	secondVersion: number,
	firstItemVersion: number,
	secondItemVersion: number,
}
export type Harness = {
	beginRound: (number, { number }, number) -> Result,
	setPhase: (GlobalPhase, number) -> Result,
	preparePickup: (PickupRequest) -> Result,
	commitPickup: (PickupRequest, number) -> Result,
	prepareReplacement: (ConfirmRequest) -> Result,
	commitReplacement: (ConfirmRequest) -> Result,
	claimDrop: (number, string, number, number, string, number) -> Result,
	extractRawForServer: (number, number, number) -> Result,
	reserveCraft: (number, number, number, number, string, number) -> (Result, CraftReservation?),
	cancelCraft: (CraftReservation, string, number) -> Result,
	consumeCraft: (CraftReservation, RecipeId, string, number) -> Result,
	choosePending: (number, "Active1" | "Active2" | "New", string, number) -> Result,
	setGadgetBoundary: (number, string?, number) -> Result,
	sealRawForGadget: (number, GadgetRawRef, number, number) -> Result,
	transferRawForGadget: (number, number, GadgetTransferRef, number) -> Result,
	setUtilityBoundary: (number, string?) -> Result,
	step: (number) -> Result,
	disconnect: (number, number) -> Result,
	transition: (number) -> Result,
	endRound: (number) -> Result,
	snapshot: () -> Snapshot,
	assertConservation: () -> (),
}

type PlayerState = {
	userId: number,
	roundId: number,
	serverSequence: number,
	lastClientSequence: number,
	slots: { SlotView },
	active: { RecipeId? },
	pendingChoice: PendingChoice?,
	offer: PickupOffer?,
	gadgetType: string?,
	gadgetStock: number,
	utilityType: string?,
	convertedCoins: number,
	nonceOrder: { string },
	nonceResults: { [string]: Result },
	reservations: { [string]: CraftReservation },
}
type MutableDrop = DropView
type State = {
	roundId: number,
	phase: GlobalPhase,
	roster: { [number]: boolean },
	players: { [number]: PlayerState },
	drops: { [string]: MutableDrop },
	consumed: { [string]: boolean },
	destroyedCombinationCount: number,
	destroyedCombinationLog: { string },
	nextItemSequence: number,
	nextDropSequence: number,
}

local InventoryModel = {}
local MAX_NONCES = 64

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function phaseOne(phase: GlobalPhase): boolean
	return phase == "Phase1Opening" or phase == "Phase1Main" or phase == "Phase1Frenzy"
end

local function copyItem(item: RawItem?): RawItem?
	if item == nil then
		return nil
	end
	return {
		itemId = item.itemId,
		ingredientId = item.ingredientId,
		state = item.state,
		version = item.version,
		sealedUntil = item.sealedUntil,
	}
end

local function copySlots(slots: { SlotView }): { SlotView }
	local result: { SlotView } = {}
	for slotId = 1, Items.BagSlots do
		local slot = slots[slotId]
		table.insert(result, {
			slotId = slot.slotId,
			version = slot.version,
			item = copyItem(slot.item),
		})
	end
	return result
end

local function copyOffer(offer: PickupOffer?): PickupOffer?
	if offer == nil then
		return nil
	end
	return {
		pickupId = offer.pickupId,
		pickupVersion = offer.pickupVersion,
		pickupGeneration = offer.pickupGeneration,
		expiresAt = offer.expiresAt,
		slotVersions = table.clone(offer.slotVersions),
		serverSequence = offer.serverSequence,
	}
end

local function copyDrop(drop: DropView): DropView
	return {
		pickupId = drop.pickupId,
		pickupVersion = drop.pickupVersion,
		pickupGeneration = drop.pickupGeneration,
		ingredientId = drop.ingredientId,
		reservedUserId = drop.reservedUserId,
		reservedUntil = drop.reservedUntil,
		expiresAt = drop.expiresAt,
		state = drop.state,
	}
end

local function copyResult(result: Result): Result
	return {
		ok = result.ok,
		reason = result.reason,
		serverSequence = result.serverSequence,
		offer = copyOffer(result.offer),
		slotId = result.slotId,
		drop = if result.drop == nil then nil else copyDrop(result.drop),
		convertedCoins = result.convertedCoins,
	}
end

local function makeSlots(): { SlotView }
	local slots: { SlotView } = {}
	for slotId = 1, Items.BagSlots do
		table.insert(slots, { slotId = slotId, version = 0, item = nil })
	end
	return slots
end

local function makePlayer(userId: number, roundId: number): PlayerState
	return {
		userId = userId,
		roundId = roundId,
		serverSequence = 0,
		lastClientSequence = 0,
		slots = makeSlots(),
		active = { nil, nil },
		pendingChoice = nil,
		offer = nil,
		gadgetType = nil,
		gadgetStock = 0,
		utilityType = nil,
		convertedCoins = 0,
		nonceOrder = {},
		nonceResults = {},
		reservations = {},
	}
end

local function slotVersions(player: PlayerState): { number }
	local versions: { number } = {}
	for slotId = 1, Items.BagSlots do
		table.insert(versions, player.slots[slotId].version)
	end
	return versions
end

local function firstEmpty(player: PlayerState): number?
	for slotId = 1, Items.BagSlots do
		if player.slots[slotId].item == nil then
			return slotId
		end
	end
	return nil
end

local function inputFailure(request: PickupRequest): string?
	if
		request.userId == 0
		or request.roundId < 1
		or request.nonce == ""
		or request.clientSequence < 1
		or request.pickupId == ""
		or request.pickupVersion < 1
		or request.pickupGeneration < 1
		or not finite(request.now)
	then
		return "INVENTORY_REQUEST_INVALID"
	end
	return nil
end

function InventoryModel.new(): Harness
	local state: State = {
		roundId = 0,
		phase = "WAITING_FOR_6",
		roster = {},
		players = {},
		drops = {},
		consumed = {},
		destroyedCombinationCount = 0,
		destroyedCombinationLog = {},
		nextItemSequence = 0,
		nextDropSequence = 0,
	}

	local function playerFor(userId: number): PlayerState?
		return state.players[userId]
	end

	local function nextSequence(player: PlayerState): number
		player.serverSequence += 1
		return player.serverSequence
	end

	local function remember(player: PlayerState, nonce: string, result: Result): Result
		local stable = copyResult(result)
		player.nonceResults[nonce] = stable
		table.insert(player.nonceOrder, nonce)
		while #player.nonceOrder > MAX_NONCES do
			local oldest = table.remove(player.nonceOrder, 1)
			player.nonceResults[oldest] = nil
		end
		return copyResult(stable)
	end

	local function beginRequest(request: PickupRequest): (PlayerState?, Result?)
		local malformed = inputFailure(request)
		if malformed ~= nil then
			return nil, { ok = false, reason = malformed }
		end
		local player = playerFor(request.userId)
		if
			player == nil
			or request.roundId ~= state.roundId
			or player.roundId ~= state.roundId
			or not state.roster[request.userId]
		then
			return nil, { ok = false, reason = "INVENTORY_PLAYER_NOT_ACTIVE_ROSTER" }
		end
		local replay = player.nonceResults[request.nonce]
		if replay ~= nil then
			return nil, copyResult(replay)
		end
		if request.clientSequence <= player.lastClientSequence then
			return nil, { ok = false, reason = "INVENTORY_SEQUENCE_OUT_OF_ORDER" }
		end
		if not phaseOne(state.phase) then
			return nil, { ok = false, reason = "INVENTORY_PHASE_LOCKED" }
		end
		return player, nil
	end

	local function acceptRequest(player: PlayerState, request: PickupRequest)
		player.lastClientSequence = request.clientSequence
	end

	local function beginRound(roundId: number, roster: { number }, _now: number): Result
		if roundId < 1 or roundId % 1 ~= 0 then
			return { ok = false, reason = "INVENTORY_ROUND_INVALID" }
		end
		local validatedRoster: { [number]: boolean } = {}
		for _, userId in roster do
			if userId == 0 or userId % 1 ~= 0 or validatedRoster[userId] then
				return { ok = false, reason = "INVENTORY_ROSTER_INVALID" }
			end
			validatedRoster[userId] = true
		end
		state.roundId = roundId
		state.phase = "Phase1Opening"
		table.clear(state.roster)
		table.clear(state.players)
		table.clear(state.drops)
		table.clear(state.consumed)
		state.destroyedCombinationCount = 0
		table.clear(state.destroyedCombinationLog)
		for _, userId in roster do
			state.roster[userId] = true
			state.players[userId] = makePlayer(userId, roundId)
		end
		return { ok = true }
	end

	local function setPhase(phase: GlobalPhase, now: number): Result
		if not finite(now) then
			return { ok = false, reason = "INVENTORY_TIME_INVALID" }
		end
		state.phase = phase
		if not phaseOne(phase) then
			for _, player in state.players do
				player.offer = nil
			end
		end
		return { ok = true }
	end

	local function preparePickup(request: PickupRequest): Result
		local player, failure = beginRequest(request)
		if failure ~= nil then
			return failure
		end
		if player == nil then
			return { ok = false, reason = "INVENTORY_PLAYER_MISSING" }
		end
		local empty = firstEmpty(player)
		if empty ~= nil then
			return {
				ok = true,
				reason = "PICKUP_READY",
				slotId = empty,
				serverSequence = player.serverSequence + 1,
			}
		end
		acceptRequest(player, request)
		local sequence = nextSequence(player)
		local offer: PickupOffer = {
			pickupId = request.pickupId,
			pickupVersion = request.pickupVersion,
			pickupGeneration = request.pickupGeneration,
			expiresAt = request.now + Items.Offer.DurationTicks / 60,
			slotVersions = slotVersions(player),
			serverSequence = sequence,
		}
		player.offer = offer
		return remember(player, request.nonce, {
			ok = false,
			reason = "BAG_FULL_OFFERED",
			offer = offer,
			serverSequence = sequence,
		})
	end

	local function commitPickup(request: PickupRequest, slotId: number): Result
		local player = playerFor(request.userId)
		if player ~= nil and request.roundId == state.roundId then
			local replay = player.nonceResults[request.nonce]
			if replay ~= nil then
				return copyResult(replay)
			end
		end
		if
			player == nil
			or request.roundId ~= state.roundId
			or slotId < 1
			or slotId > Items.BagSlots
			or player.slots[slotId].item ~= nil
		then
			return { ok = false, reason = "PICKUP_COMMIT_INVALID" }
		end
		state.nextItemSequence += 1
		local slot = player.slots[slotId]
		slot.version += 1
		slot.item = {
			itemId = string.format("R%d-I%06d", state.roundId, state.nextItemSequence),
			ingredientId = request.ingredientId,
			state = "Bag",
			version = 1,
		}
		player.offer = nil
		acceptRequest(player, request)
		return remember(player, request.nonce, {
			ok = true,
			reason = "PICKUP_INSERTED",
			slotId = slotId,
			serverSequence = nextSequence(player),
		})
	end

	local function prepareReplacement(request: ConfirmRequest): Result
		local malformed = inputFailure(request)
		if malformed ~= nil then
			return { ok = false, reason = malformed }
		end
		local player = playerFor(request.userId)
		if
			player == nil
			or request.roundId ~= state.roundId
			or not state.roster[request.userId]
		then
			return { ok = false, reason = "INVENTORY_PLAYER_NOT_ACTIVE_ROSTER" }
		end
		local replay = player.nonceResults[request.nonce]
		if replay ~= nil then
			return copyResult(replay)
		end
		if request.clientSequence <= player.lastClientSequence then
			return { ok = false, reason = "INVENTORY_SEQUENCE_OUT_OF_ORDER" }
		end
		if not phaseOne(state.phase) then
			return { ok = false, reason = "INVENTORY_PHASE_LOCKED" }
		end
		local offer = player.offer
		if
			offer == nil
			or offer.serverSequence ~= request.offerSequence
			or offer.pickupId ~= request.pickupId
			or offer.pickupVersion ~= request.pickupVersion
			or offer.pickupGeneration ~= request.pickupGeneration
		then
			return { ok = false, reason = "OFFER_STALE" }
		end
		if request.now > offer.expiresAt then
			player.offer = nil
			return { ok = false, reason = "OFFER_EXPIRED" }
		end
		if #request.expectedSlotVersions ~= Items.BagSlots then
			return { ok = false, reason = "OFFER_SLOT_VERSIONS_INVALID" }
		end
		for slotId = 1, Items.BagSlots do
			if request.expectedSlotVersions[slotId] ~= offer.slotVersions[slotId] then
				return { ok = false, reason = "OFFER_NONCE_SLOT_MISMATCH" }
			end
		end
		local empty = firstEmpty(player)
		if empty ~= nil then
			return { ok = true, reason = "REPLACEMENT_READY_EMPTY", slotId = empty }
		end
		if request.selectedSlotId < 1 or request.selectedSlotId > Items.BagSlots then
			return { ok = false, reason = "REPLACEMENT_SLOT_INVALID" }
		end
		local selected = player.slots[request.selectedSlotId]
		if
			selected.item == nil
			or selected.version ~= request.selectedSlotVersion
			or selected.version ~= offer.slotVersions[request.selectedSlotId]
		then
			return { ok = false, reason = "REPLACEMENT_SLOT_STALE" }
		end
		for slotId = 1, Items.BagSlots do
			if player.slots[slotId].version ~= offer.slotVersions[slotId] then
				return { ok = false, reason = "REPLACEMENT_BAG_STALE" }
			end
		end
		return { ok = true, reason = "REPLACEMENT_READY_SWAP", slotId = request.selectedSlotId }
	end

	local function commitReplacement(request: ConfirmRequest): Result
		local player = playerFor(request.userId)
		if player == nil or request.roundId ~= state.roundId then
			return { ok = false, reason = "REPLACEMENT_COMMIT_INVALID" }
		end
		local replay = player.nonceResults[request.nonce]
		if replay ~= nil then
			return copyResult(replay)
		end
		local empty = firstEmpty(player)
		local slotId = empty or request.selectedSlotId
		local selected = player.slots[slotId]
		local outgoing = selected.item
		state.nextItemSequence += 1
		selected.version += 1
		selected.item = {
			itemId = string.format("R%d-I%06d", state.roundId, state.nextItemSequence),
			ingredientId = request.ingredientId,
			state = "Bag",
			version = 1,
		}
		player.offer = nil
		local drop: DropView? = nil
		if empty == nil and outgoing ~= nil then
			state.nextDropSequence += 1
			drop = {
				pickupId = string.format("R%d-D%06d", state.roundId, state.nextDropSequence),
				pickupVersion = 1,
				pickupGeneration = 1,
				ingredientId = outgoing.ingredientId,
				reservedUserId = request.userId,
				reservedUntil = request.now + Items.Offer.OwnerTicks / 60,
				expiresAt = request.now + Items.Offer.LifetimeTicks / 60,
				state = "World",
			}
			state.drops[drop.pickupId] = drop
		end
		local result: Result = {
			ok = true,
			reason = if empty == nil then "REPLACEMENT_SWAPPED" else "REPLACEMENT_INSERTED_EMPTY",
			slotId = slotId,
			drop = drop,
			serverSequence = nextSequence(player),
		}
		acceptRequest(player, request)
		return remember(player, request.nonce, result)
	end

	local function claimDrop(
		userId: number,
		pickupId: string,
		generation: number,
		now: number,
		nonce: string,
		clientSequence: number
	): Result
		local drop = state.drops[pickupId]
		if drop == nil or drop.state ~= "World" then
			return { ok = false, reason = "DROP_NOT_WORLD" }
		end
		if generation ~= drop.pickupGeneration then
			return { ok = false, reason = "DROP_GENERATION_STALE" }
		end
		if now >= drop.expiresAt then
			state.drops[pickupId] = nil
			return { ok = false, reason = "DROP_EXPIRED" }
		end
		if userId ~= drop.reservedUserId and now < drop.reservedUntil then
			return { ok = false, reason = "DROP_OWNER_RESERVED" }
		end
		local request: PickupRequest = {
			userId = userId,
			roundId = state.roundId,
			nonce = nonce,
			clientSequence = clientSequence,
			now = now,
			pickupId = drop.pickupId,
			pickupVersion = drop.pickupVersion,
			pickupGeneration = drop.pickupGeneration,
			ingredientId = drop.ingredientId,
		}
		local prepared = preparePickup(request)
		if not prepared.ok then
			return prepared
		end
		if prepared.slotId == nil then
			return { ok = false, reason = "DROP_SLOT_MISSING" }
		end
		state.drops[pickupId] = nil
		return commitPickup(request, prepared.slotId)
	end

	local function extractRawForServer(
		userId: number,
		slotId: number,
		expectedVersion: number
	): Result
		local player = playerFor(userId)
		if player == nil or slotId < 1 or slotId > Items.BagSlots then
			return { ok = false, reason = "RAW_EXTRACTION_INVALID" }
		end
		local slot = player.slots[slotId]
		if slot.item == nil or slot.item.state ~= "Bag" or slot.version ~= expectedVersion then
			return { ok = false, reason = "RAW_EXTRACTION_STALE" }
		end
		state.consumed[slot.item.itemId] = true
		slot.item = nil
		slot.version += 1
		return {
			ok = true,
			reason = "RAW_EXTRACTED",
			slotId = slotId,
			serverSequence = nextSequence(player),
		}
	end
	local function reserveCraft(
		userId: number,
		firstSlotId: number,
		secondSlotId: number,
		roundId: number,
		reservationId: string,
		_now: number
	): (Result, CraftReservation?)
		local player = playerFor(userId)
		if
			player == nil
			or roundId ~= state.roundId
			or not phaseOne(state.phase)
			or player.pendingChoice ~= nil
			or reservationId == ""
			or firstSlotId == secondSlotId
			or firstSlotId < 1
			or secondSlotId < 1
			or firstSlotId > Items.BagSlots
			or secondSlotId > Items.BagSlots
		then
			return { ok = false, reason = "CRAFT_RESERVATION_INVALID" }, nil
		end
		local first = player.slots[firstSlotId]
		local second = player.slots[secondSlotId]
		if first.item == nil or second.item == nil then
			return { ok = false, reason = "CRAFT_INPUT_MISSING" }, nil
		end
		if first.item.state ~= "Bag" or second.item.state ~= "Bag" then
			return { ok = false, reason = "CRAFT_INPUT_NOT_BAG" }, nil
		end
		local reservation: CraftReservation = {
			reservationId = reservationId,
			userId = userId,
			roundId = roundId,
			firstSlotId = firstSlotId,
			secondSlotId = secondSlotId,
			firstItemId = first.item.itemId,
			secondItemId = second.item.itemId,
			firstVersion = first.version,
			secondVersion = second.version,
			firstItemVersion = first.item.version,
			secondItemVersion = second.item.version,
		}
		first.item.state = "ReservedForCraft"
		first.item.version += 1
		first.version += 1
		second.item.state = "ReservedForCraft"
		second.item.version += 1
		second.version += 1
		player.reservations[reservationId] = reservation
		player.offer = nil
		return { ok = true, reason = "CRAFT_RESERVED", serverSequence = nextSequence(player) },
			reservation
	end

	local function matchingReservation(player: PlayerState, reservation: CraftReservation): boolean
		local current = player.reservations[reservation.reservationId]
		if current == nil then
			return false
		end
		local first = player.slots[reservation.firstSlotId].item
		local second = player.slots[reservation.secondSlotId].item
		return first ~= nil
			and second ~= nil
			and first.itemId == reservation.firstItemId
			and second.itemId == reservation.secondItemId
			and first.state == "ReservedForCraft"
			and second.state == "ReservedForCraft"
	end

	local function cancelCraft(reservation: CraftReservation, _nonce: string, _now: number): Result
		local player = playerFor(reservation.userId)
		if player == nil or not matchingReservation(player, reservation) then
			return { ok = false, reason = "CRAFT_RESERVATION_STALE" }
		end
		local first = player.slots[reservation.firstSlotId]
		local second = player.slots[reservation.secondSlotId]
		if first.item ~= nil then
			first.item.state = "Bag"
			first.item.version = reservation.firstItemVersion
			first.version = reservation.firstVersion
		end
		if second.item ~= nil then
			second.item.state = "Bag"
			second.item.version = reservation.secondItemVersion
			second.version = reservation.secondVersion
		end
		player.reservations[reservation.reservationId] = nil
		return { ok = true, reason = "CRAFT_CANCELED", serverSequence = nextSequence(player) }
	end

	local function consumeCraft(
		reservation: CraftReservation,
		recipeId: RecipeId,
		_nonce: string,
		now: number
	): Result
		local player = playerFor(reservation.userId)
		if player == nil or not matchingReservation(player, reservation) then
			return { ok = false, reason = "CRAFT_RESERVATION_STALE" }
		end
		for _, equipped in player.active do
			if equipped == recipeId then
				return { ok = false, reason = "COMBINATION_DUPLICATE" }
			end
		end
		for _, slotId in { reservation.firstSlotId, reservation.secondSlotId } do
			local slot = player.slots[slotId]
			if slot.item ~= nil then
				state.consumed[slot.item.itemId] = true
			end
			slot.item = nil
			slot.version += 1
		end
		player.reservations[reservation.reservationId] = nil
		if player.active[1] == nil then
			player.active[1] = recipeId
			return {
				ok = true,
				reason = "COMBINATION_EQUIPPED_1",
				serverSequence = nextSequence(player),
			}
		elseif player.active[2] == nil then
			player.active[2] = recipeId
			return {
				ok = true,
				reason = "COMBINATION_EQUIPPED_2",
				serverSequence = nextSequence(player),
			}
		end
		player.pendingChoice = {
			recipeId = recipeId,
			expiresAt = now + Items.Offer.PendingChoiceTicks / 60,
			version = nextSequence(player),
		}
		return {
			ok = true,
			reason = "COMBINATION_PENDING_CHOICE",
			serverSequence = player.serverSequence,
		}
	end

	local function choosePending(
		userId: number,
		choice: "Active1" | "Active2" | "New",
		_nonce: string,
		_now: number
	): Result
		local player = playerFor(userId)
		if player == nil or player.pendingChoice == nil then
			return { ok = false, reason = "PENDING_CHOICE_MISSING" }
		end
		local pending = player.pendingChoice
		if choice == "Active1" then
			state.destroyedCombinationCount += 1
			table.insert(
				state.destroyedCombinationLog,
				`P{userId}:Active1:{tostring(player.active[1])}`
			)
			player.active[1] = pending.recipeId
		elseif choice == "Active2" then
			state.destroyedCombinationCount += 1
			table.insert(
				state.destroyedCombinationLog,
				`P{userId}:Active2:{tostring(player.active[2])}`
			)
			player.active[2] = pending.recipeId
		elseif choice == "New" then
			state.destroyedCombinationCount += 1
			table.insert(state.destroyedCombinationLog, `P{userId}:Pending:{pending.recipeId}`)
		else
			return { ok = false, reason = "PENDING_CHOICE_INVALID" }
		end
		player.pendingChoice = nil
		return {
			ok = true,
			reason = "PENDING_CHOICE_RESOLVED",
			serverSequence = nextSequence(player),
		}
	end

	local function setGadgetBoundary(userId: number, gadgetType: string?, stock: number): Result
		local player = playerFor(userId)
		if player == nil or stock < 0 or stock % 1 ~= 0 then
			return { ok = false, reason = "GADGET_BOUNDARY_INVALID" }
		end
		player.gadgetType = gadgetType
		player.gadgetStock = stock
		return { ok = true }
	end

	local function setUtilityBoundary(userId: number, utilityType: string?): Result
		local player = playerFor(userId)
		if player == nil then
			return { ok = false, reason = "UTILITY_BOUNDARY_INVALID" }
		end
		player.utilityType = utilityType
		return { ok = true }
	end

	local function step(now: number): Result
		if not finite(now) then
			return { ok = false, reason = "INVENTORY_TIME_INVALID" }
		end
		for _, player in state.players do
			if player.offer ~= nil and now > player.offer.expiresAt then
				player.offer = nil
			end
			if player.pendingChoice ~= nil and now >= player.pendingChoice.expiresAt then
				table.insert(
					state.destroyedCombinationLog,
					`P{player.userId}:Pending:{player.pendingChoice.recipeId}`
				)
				player.pendingChoice = nil
				state.destroyedCombinationCount += 1
				nextSequence(player)
			end
		end
		for pickupId, drop in state.drops do
			if now >= drop.expiresAt then
				state.drops[pickupId] = nil
			end
		end
		return { ok = true }
	end

	local function destroyPlayerRoundState(player: PlayerState, destroyActives: boolean)
		if player.pendingChoice ~= nil then
			table.insert(
				state.destroyedCombinationLog,
				`P{player.userId}:Pending:{player.pendingChoice.recipeId}`
			)
			player.pendingChoice = nil
			state.destroyedCombinationCount += 1
		end
		if destroyActives then
			for slotId = 1, 2 do
				if player.active[slotId] ~= nil then
					table.insert(
						state.destroyedCombinationLog,
						`P{player.userId}:Active{slotId}:{player.active[slotId]}`
					)
					state.destroyedCombinationCount += 1
					player.active[slotId] = nil
				end
			end
		end
		for slotId = 1, Items.BagSlots do
			local slot = player.slots[slotId]
			if slot.item ~= nil then
				state.consumed[slot.item.itemId] = true
				slot.item = nil
				slot.version += 1
			end
		end
		player.offer = nil
		table.clear(player.reservations)
	end

	local function disconnect(userId: number, _now: number): Result
		local player = playerFor(userId)
		if player == nil then
			return { ok = false, reason = "INVENTORY_PLAYER_MISSING" }
		end
		destroyPlayerRoundState(player, true)
		state.roster[userId] = nil
		for pickupId, drop in state.drops do
			if drop.reservedUserId == userId then
				state.drops[pickupId] = nil
			end
		end
		return { ok = true, reason = "INVENTORY_DISCONNECTED" }
	end

	local function transition(now: number): Result
		if not finite(now) then
			return { ok = false, reason = "INVENTORY_TIME_INVALID" }
		end
		if state.phase == "Transition" then
			return { ok = true, reason = "INVENTORY_TRANSITION_ALREADY_APPLIED" }
		end
		state.phase = "Transition"
		for _, player in state.players do
			if player.pendingChoice ~= nil then
				table.insert(
					state.destroyedCombinationLog,
					`P{player.userId}:Pending:{player.pendingChoice.recipeId}`
				)
				player.pendingChoice = nil
				state.destroyedCombinationCount += 1
			end
			local converted = 0
			for slotId = 1, Items.BagSlots do
				local slot = player.slots[slotId]
				if slot.item ~= nil then
					converted += 1
					state.consumed[slot.item.itemId] = true
					slot.item = nil
					slot.version += 1
				end
			end
			player.convertedCoins = math.min(converted, Items.BagSlots)
			player.offer = nil
			table.clear(player.reservations)
		end
		table.clear(state.drops)
		return { ok = true }
	end

	local function endRound(_now: number): Result
		for _, player in state.players do
			destroyPlayerRoundState(player, true)
		end
		table.clear(state.drops)
		table.clear(state.roster)
		state.phase = "WAITING_FOR_6"
		return { ok = true }
	end

	local function sealRawForGadget(
		userId: number,
		reference: GadgetRawRef,
		now: number,
		sealedUntil: number
	): Result
		local player = playerFor(userId)
		if
			player == nil
			or not phaseOne(state.phase)
			or not finite(now)
			or not finite(sealedUntil)
		then
			return { ok = false, reason = "GADGET_INVENTORY_UNAVAILABLE" }
		end
		if reference.userId ~= userId then
			return { ok = false, reason = "SEAL_TARGET_INVALID" }
		end
		for _, slot in player.slots do
			local item = slot.item
			if slot.slotId == reference.slotId then
				if
					item == nil
					or item.itemId ~= reference.itemId
					or slot.version ~= reference.slotVersion
					or item.version ~= reference.itemVersion
					or item.state ~= "Bag"
					or reference.state ~= "Bag"
					or (item.sealedUntil or 0) > now
				then
					return { ok = false, reason = "SEAL_TARGET_INVALID" }
				end
				item.sealedUntil = sealedUntil
				item.version += 1
				slot.version += 1
				return { ok = true, reason = "GADGET_ITEM_SEALED", itemId = item.itemId }
			end
		end
		return { ok = false, reason = "SEAL_TARGET_INVALID" }
	end

	local function transferRawForGadget(
		actorUserId: number,
		targetUserId: number,
		reference: GadgetTransferRef,
		now: number
	): Result
		local actor = playerFor(actorUserId)
		local target = playerFor(targetUserId)
		if actor == nil or target == nil or not phaseOne(state.phase) or not finite(now) then
			return { ok = false, reason = "GADGET_INVENTORY_UNAVAILABLE" }
		end
		local targetCount = 0
		local sourceSlot: SlotView? = nil
		for _, slot in target.slots do
			if slot.item ~= nil then
				targetCount += 1
				if slot.slotId == reference.source.slotId then
					sourceSlot = slot
				end
			end
		end
		local destinationSlotId = firstEmpty(actor)
		local item = if sourceSlot then sourceSlot.item else nil
		if
			reference.source.userId ~= targetUserId
			or targetCount < 3
			or destinationSlotId ~= reference.destinationSlotId
			or item == nil
			or item.itemId ~= reference.source.itemId
			or (sourceSlot :: SlotView).version ~= reference.source.slotVersion
			or item.version ~= reference.source.itemVersion
			or item.state ~= "Bag"
			or reference.source.state ~= "Bag"
			or (item.sealedUntil or 0) > now
			or actor.slots[reference.destinationSlotId].version
				~= reference.destinationSlotVersion
		then
			return { ok = false, reason = "THEFT_TARGET_INVALID" }
		end
		(sourceSlot :: SlotView).item = nil
		(sourceSlot :: SlotView).version += 1
		local destination = actor.slots[destinationSlotId]
		destination.item = item
		destination.version += 1
		item.version += 1
		return { ok = true, reason = "GADGET_ITEM_STOLEN", itemId = item.itemId }
	end

	local function snapshot(): Snapshot
		local players: { PlayerSnapshot } = {}
		local userIds: { number } = {}
		for userId in state.players do
			table.insert(userIds, userId)
		end
		table.sort(userIds)
		for _, userId in userIds do
			local player = state.players[userId]
			table.insert(players, {
				userId = userId,
				roundId = player.roundId,
				serverSequence = player.serverSequence,
				slots = copySlots(player.slots),
				active = table.clone(player.active),
				pendingChoice = if player.pendingChoice == nil
					then nil
					else table.clone(player.pendingChoice),
				offer = copyOffer(player.offer),
				gadgetType = player.gadgetType,
				gadgetStock = player.gadgetStock,
				utilityType = player.utilityType,
				convertedCoins = player.convertedCoins,
			})
		end
		local drops: { DropView } = {}
		for _, drop in state.drops do
			table.insert(drops, copyDrop(drop))
		end
		table.sort(drops, function(left: DropView, right: DropView): boolean
			return left.pickupId < right.pickupId
		end)
		local consumedItemIds: { string } = {}
		for itemId in state.consumed do
			table.insert(consumedItemIds, itemId)
		end
		table.sort(consumedItemIds)
		return {
			roundId = state.roundId,
			phase = state.phase,
			players = players,
			drops = drops,
			consumedItemIds = consumedItemIds,
			destroyedCombinationCount = state.destroyedCombinationCount,
			destroyedCombinationLog = table.clone(state.destroyedCombinationLog),
		}
	end

	local function assertConservation()
		local locations: { [string]: string } = {}
		for _, player in state.players do
			for slotId = 1, Items.BagSlots do
				local item = player.slots[slotId].item
				if item ~= nil then
					if locations[item.itemId] ~= nil or state.consumed[item.itemId] then
						error("INVENTORY_CONSERVATION_DUPLICATE:" .. item.itemId)
					end
					locations[item.itemId] = string.format("P%d:S%d", player.userId, slotId)
				end
			end
		end
	end

	return table.freeze({
		beginRound = beginRound,
		setPhase = setPhase,
		preparePickup = preparePickup,
		commitPickup = commitPickup,
		prepareReplacement = prepareReplacement,
		commitReplacement = commitReplacement,
		claimDrop = claimDrop,
		extractRawForServer = extractRawForServer,
		reserveCraft = reserveCraft,
		cancelCraft = cancelCraft,
		consumeCraft = consumeCraft,
		choosePending = choosePending,
		setGadgetBoundary = setGadgetBoundary,
		sealRawForGadget = sealRawForGadget,
		transferRawForGadget = transferRawForGadget,
		setUtilityBoundary = setUtilityBoundary,
		step = step,
		disconnect = disconnect,
		transition = transition,
		endRound = endRound,
		snapshot = snapshot,
		assertConservation = assertConservation,
	})
end

return table.freeze(InventoryModel)
