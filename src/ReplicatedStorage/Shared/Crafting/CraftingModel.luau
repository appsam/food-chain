--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Crafting = require(ReplicatedStorage.Shared.Config.Crafting)
local InventoryModel = require(ReplicatedStorage.Shared.Inventory.InventoryModel)

type InventoryHarness = InventoryModel.Harness
type Reservation = InventoryModel.CraftReservation

export type StartRequest = {
	userId: number,
	roundId: number,
	faceId: number,
	recipeId: string,
	slotA: number,
	slotB: number,
	slotAVersion: number,
	slotBVersion: number,
	sequence: number,
	nonce: string,
	localTick: number,
	inRange: boolean,
}
export type Result = { ok: boolean, reason: string?, completeTick: number?, faceId: number? }
export type ChannelView = {
	userId: number,
	faceId: number,
	recipeId: string,
	startedTick: number,
	completeTick: number,
	leaseExpiresTick: number,
	protected: boolean,
}
export type RelocationView = {
	startedTick: number,
	completeTick: number,
	completedTick: number?,
	completed: boolean,
	deaths: number,
	cooldownDeadline: number,
}
export type Snapshot = {
	roundId: number,
	phase: string,
	faces: { [number]: ChannelView },
	channels: { [number]: ChannelView },
	protectionUntil: { [number]: number },
	reacquireAt: { [number]: number },
	relocations: { [number]: RelocationView },
	completionCount: number,
	cancelCount: number,
}
export type Harness = {
	beginRound: (number, { number }, number) -> Result,
	setPhase: (string, number) -> Result,
	start: (StartRequest) -> Result,
	cancel: (number, string, number) -> Result,
	rangeExit: (number, number) -> Result,
	hostileDisplacement: (number, number, boolean) -> Result,
	voidContact: (number, number, number) -> Result,
	step: (number) -> Result,
	transition: (number) -> Result,
	disconnect: (number, number) -> Result,
	snapshot: () -> Snapshot,
}

type Channel = ChannelView & { reservation: Reservation }

local CraftingModel = {}

local function finiteInteger(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge and value % 1 == 0
end

local function phaseOne(phase: string): boolean
	return phase == "Phase1Opening" or phase == "Phase1Main" or phase == "Phase1Frenzy"
end

local function sameInputs(
	actualA: string,
	actualB: string,
	expectedA: string,
	expectedB: string
): boolean
	return (actualA == expectedA and actualB == expectedB)
		or (actualA == expectedB and actualB == expectedA)
end

function CraftingModel.new(inventory: InventoryHarness): Harness
	local roundId = 0
	local phaseStartedAt = 0
	local phase = "WAITING_FOR_6"
	local roster: { [number]: boolean } = {}
	local faces: { [number]: Channel } = {}
	local channels: { [number]: Channel } = {}
	local protectionUntil: { [number]: number } = {}
	local reacquireAt: { [number]: number } = {}
	local relocations: { [number]: RelocationView } = {}
	local lastSequence: { [number]: number } = {}
	local nonceResults: { [number]: { [string]: Result } } = {}
	local completionCount = 0
	local cancelCount = 0

	local function inventoryTime(tick: number): number
		return phaseStartedAt + tick / Crafting.TickRate
	end

	local function result(
		ok: boolean,
		reason: string,
		faceId: number?,
		completeTick: number?
	): Result
		return { ok = ok, reason = reason, faceId = faceId, completeTick = completeTick }
	end

	local function release(channel: Channel)
		if faces[channel.faceId] == channel then
			faces[channel.faceId] = nil
		end
		if channels[channel.userId] == channel then
			channels[channel.userId] = nil
		end
	end

	local function cancelChannel(userId: number, reason: string, tick: number): Result
		local channel = channels[userId]
		if channel == nil then
			return result(false, "CRAFT_CHANNEL_MISSING", nil, nil)
		end
		local canceled = inventory.cancelCraft(
			channel.reservation,
			`cancel:{reason}:{tick}`,
			inventoryTime(tick)
		)
		if not canceled.ok then
			return result(false, canceled.reason or "CRAFT_CANCEL_FAILED", channel.faceId, nil)
		end
		release(channel)
		cancelCount += 1
		if reason == "EXPLICIT_CANCEL" then
			reacquireAt[userId] = tick + Crafting.VoluntaryReacquireTicks
		end
		return result(true, "CRAFT_CANCELED", channel.faceId, nil)
	end

	local function beginRound(
		newRoundId: number,
		users: { number },
		newPhaseStartedAt: number
	): Result
		if
			not finiteInteger(newRoundId)
			or newRoundId < 1
			or newPhaseStartedAt ~= newPhaseStartedAt
			or newPhaseStartedAt == math.huge
			or newPhaseStartedAt == -math.huge
		then
			return result(false, "CRAFT_ROUND_INVALID", nil, nil)
		end
		roundId = newRoundId
		phaseStartedAt = newPhaseStartedAt
		phase = "Phase1Opening"
		table.clear(roster)
		table.clear(faces)
		table.clear(channels)
		table.clear(protectionUntil)
		table.clear(reacquireAt)
		table.clear(relocations)
		table.clear(lastSequence)
		table.clear(nonceResults)
		completionCount = 0
		cancelCount = 0
		for _, userId in users do
			roster[userId] = true
			nonceResults[userId] = {}
		end
		return result(true, "CRAFT_ROUND_STARTED", nil, nil)
	end

	local function setPhase(nextPhase: string, tick: number): Result
		if not finiteInteger(tick) then
			return result(false, "CRAFT_TICK_INVALID", nil, nil)
		end
		if phaseOne(phase) and not phaseOne(nextPhase) then
			for userId, channel in channels do
				local canceled = cancelChannel(userId, "PHASE_TRANSITION", tick)
				if not canceled.ok then
					release(channel)
				end
			end
		end
		phase = nextPhase
		return result(true, "CRAFT_PHASE_SET", nil, nil)
	end

	local function start(request: StartRequest): Result
		if
			not finiteInteger(request.userId)
			or not finiteInteger(request.roundId)
			or not finiteInteger(request.faceId)
			or not finiteInteger(request.slotA)
			or not finiteInteger(request.slotB)
			or not finiteInteger(request.slotAVersion)
			or not finiteInteger(request.slotBVersion)
			or not finiteInteger(request.sequence)
			or not finiteInteger(request.localTick)
			or request.nonce == ""
		then
			return result(false, "CRAFT_REQUEST_INVALID", nil, nil)
		end
		local perUser = nonceResults[request.userId]
		if perUser ~= nil and perUser[request.nonce] ~= nil then
			return table.clone(perUser[request.nonce])
		end
		if request.roundId ~= roundId or not roster[request.userId] then
			return result(false, "CRAFT_PLAYER_NOT_ACTIVE_ROSTER", nil, nil)
		end
		if request.sequence <= (lastSequence[request.userId] or 0) then
			return result(false, "CRAFT_SEQUENCE_OUT_OF_ORDER", nil, nil)
		end
		if not phaseOne(phase) then
			return result(false, "CRAFT_PHASE_LOCKED", nil, nil)
		end
		if request.localTick > Crafting.LastStartTick then
			return result(false, "CRAFT_START_LOCKED", nil, nil)
		end
		if request.faceId < 1 or request.faceId > Crafting.FaceCount then
			return result(false, "CRAFT_FACE_INVALID", nil, nil)
		end
		if
			request.slotA == request.slotB
			or request.slotA < 1
			or request.slotB < 1
			or request.slotA > 6
			or request.slotB > 6
		then
			return result(false, "CRAFT_SLOTS_INVALID", nil, nil)
		end
		if channels[request.userId] ~= nil then
			return result(false, "CRAFT_ALREADY_CHANNELING", nil, nil)
		end
		local recipe = Crafting.RecipesById[request.recipeId]
		if recipe == nil then
			return result(false, "CRAFT_RECIPE_INVALID", nil, nil)
		end
		local playerSnapshot = nil
		for _, player in inventory.snapshot().players do
			if player.userId == request.userId then
				playerSnapshot = player
				break
			end
		end
		if playerSnapshot == nil then
			return result(false, "CRAFT_INVENTORY_MISSING", nil, nil)
		end
		-- Duplicate rejection deliberately precedes face lookup and reservation.
		for _, equipped in playerSnapshot.active do
			if equipped == request.recipeId then
				return result(false, "COMBINATION_DUPLICATE", nil, nil)
			end
		end
		if playerSnapshot.pendingChoice ~= nil then
			return result(false, "PENDING_CHOICE_ACTIVE", nil, nil)
		end
		local slotA = playerSnapshot.slots[request.slotA]
		local slotB = playerSnapshot.slots[request.slotB]
		if slotA.item == nil or slotB.item == nil then
			return result(false, "CRAFT_INPUT_MISSING", nil, nil)
		end
		if slotA.version ~= request.slotAVersion or slotB.version ~= request.slotBVersion then
			return result(false, "CRAFT_INPUT_VERSION_STALE", nil, nil)
		end
		if
			not sameInputs(
				slotA.item.ingredientId,
				slotB.item.ingredientId,
				recipe.Ingredients[1],
				recipe.Ingredients[2]
			)
		then
			return result(false, "CRAFT_INPUT_MISMATCH", nil, nil)
		end
		if not request.inRange then
			return result(false, "CRAFT_OUT_OF_RANGE", nil, nil)
		end
		if request.localTick < (reacquireAt[request.userId] or 0) then
			return result(false, "CRAFT_REACQUIRE_DELAY", nil, nil)
		end
		if faces[request.faceId] ~= nil then
			return result(false, "FACE_BUSY", request.faceId, nil)
		end
		local reserved, reservation = inventory.reserveCraft(
			request.userId,
			request.slotA,
			request.slotB,
			request.roundId,
			request.nonce,
			inventoryTime(request.localTick)
		)
		if not reserved.ok or reservation == nil then
			return result(false, reserved.reason or "CRAFT_RESERVE_FAILED", nil, nil)
		end
		local protected = (protectionUntil[request.userId] or -1) >= request.localTick
		if protected then
			protectionUntil[request.userId] = nil
		end
		local channel: Channel = {
			userId = request.userId,
			faceId = request.faceId,
			recipeId = request.recipeId,
			startedTick = request.localTick,
			completeTick = request.localTick + Crafting.ChannelTicks,
			leaseExpiresTick = request.localTick + Crafting.FaceLeaseTicks,
			protected = protected,
			reservation = reservation,
		}
		faces[request.faceId] = channel
		channels[request.userId] = channel
		lastSequence[request.userId] = request.sequence
		local accepted = result(true, "CRAFT_STARTED", request.faceId, channel.completeTick)
		if perUser ~= nil then
			perUser[request.nonce] = table.clone(accepted)
		end
		return accepted
	end

	local function cancel(userId: number, reason: string, tick: number): Result
		return cancelChannel(userId, reason, tick)
	end

	local function rangeExit(userId: number, tick: number): Result
		return cancelChannel(userId, "RANGE_EXIT", tick)
	end

	local function hostileDisplacement(userId: number, tick: number, playerCreated: boolean): Result
		local channel = channels[userId]
		if channel == nil then
			return result(false, "CRAFT_CHANNEL_MISSING", nil, nil)
		end
		if playerCreated and channel.protected then
			return result(true, "DISPLACEMENT_IGNORED", channel.faceId, channel.completeTick)
		end
		local canceled = cancelChannel(userId, "HOSTILE_DISPLACEMENT", tick)
		if canceled.ok and playerCreated then
			protectionUntil[userId] = tick + Crafting.HostileProtectionTicks
			canceled.reason = "CRAFT_CANCELED_HOSTILE"
		end
		return canceled
	end

	local function voidContact(userId: number, tick: number, cooldownDeadline: number): Result
		if not finiteInteger(tick) or cooldownDeadline ~= cooldownDeadline then
			return result(false, "VOID_REQUEST_INVALID", nil, nil)
		end
		if not phaseOne(phase) then
			return result(false, "CRAFT_PHASE_LOCKED", nil, nil)
		end
		if channels[userId] ~= nil then
			local canceled = cancelChannel(userId, "VOID_CONTACT", tick)
			if not canceled.ok then
				return canceled
			end
		end
		relocations[userId] = {
			startedTick = tick,
			completeTick = tick + Crafting.VoidRelocationTicks,
			completedTick = nil,
			completed = false,
			deaths = 0,
			cooldownDeadline = cooldownDeadline,
		}
		return result(true, "VOID_RELOCATION_STARTED", nil, tick + Crafting.VoidRelocationTicks)
	end

	local function step(tick: number): Result
		if not finiteInteger(tick) then
			return result(false, "CRAFT_TICK_INVALID", nil, nil)
		end
		local due: { Channel } = {}
		for _, channel in channels do
			if tick >= channel.completeTick then
				table.insert(due, channel)
			end
		end
		table.sort(due, function(left: Channel, right: Channel): boolean
			return left.faceId < right.faceId
		end)
		for _, channel in due do
			if channels[channel.userId] == channel then
				local consumed = inventory.consumeCraft(
					channel.reservation,
					channel.recipeId :: any,
					`complete:{channel.userId}:{tick}`,
					inventoryTime(tick)
				)
				if consumed.ok then
					completionCount += 1
				else
					inventory.cancelCraft(
						channel.reservation,
						"complete-failed",
						inventoryTime(tick)
					)
				end
				release(channel)
			end
		end
		for _, relocation in relocations do
			if not relocation.completed and tick >= relocation.completeTick then
				relocation.completed = true
				relocation.completedTick = relocation.completeTick
			end
		end
		inventory.step(inventoryTime(tick))
		return result(true, "CRAFT_STEP", nil, nil)
	end

	local function transition(tick: number): Result
		setPhase("Transition", tick)
		inventory.transition(inventoryTime(tick))
		return result(true, "CRAFT_TRANSITIONED", nil, nil)
	end

	local function disconnect(userId: number, tick: number): Result
		local channel = channels[userId]
		if channel ~= nil then
			local canceled = cancelChannel(userId, "PLAYER_DISCONNECT", tick)
			if not canceled.ok then
				release(channel)
			end
		end
		roster[userId] = nil
		inventory.disconnect(userId, inventoryTime(tick))
		return result(true, "CRAFT_PLAYER_DISCONNECTED", nil, nil)
	end

	local function snapshot(): Snapshot
		local faceViews: { [number]: ChannelView } = {}
		local channelViews: { [number]: ChannelView } = {}
		for faceId, channel in faces do
			local view: ChannelView = {
				userId = channel.userId,
				faceId = channel.faceId,
				recipeId = channel.recipeId,
				startedTick = channel.startedTick,
				completeTick = channel.completeTick,
				leaseExpiresTick = channel.leaseExpiresTick,
				protected = channel.protected,
			}
			faceViews[faceId] = view
			channelViews[channel.userId] = table.clone(view)
		end
		local relocationViews: { [number]: RelocationView } = {}
		for userId, relocation in relocations do
			relocationViews[userId] = table.clone(relocation)
		end
		return {
			roundId = roundId,
			phase = phase,
			faces = faceViews,
			channels = channelViews,
			protectionUntil = table.clone(protectionUntil),
			reacquireAt = table.clone(reacquireAt),
			relocations = relocationViews,
			completionCount = completionCount,
			cancelCount = cancelCount,
		}
	end

	return table.freeze({
		beginRound = beginRound,
		setPhase = setPhase,
		start = start,
		cancel = cancel,
		rangeExit = rangeExit,
		hostileDisplacement = hostileDisplacement,
		voidContact = voidContact,
		step = step,
		transition = transition,
		disconnect = disconnect,
		snapshot = snapshot,
	})
end

return table.freeze(CraftingModel)
