--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Items = require(ReplicatedStorage.Shared.Config.Items)
local PlayerJourney = require(ReplicatedStorage.Shared.Config.PlayerJourney)
local Recipes = require(ReplicatedStorage.Shared.Config.Recipes)
local RoundConfig = require(ReplicatedStorage.Shared.Config.Round)
local SpawnModel = require(ReplicatedStorage.Shared.Loot.SpawnModel)
local DeterministicRng = require(ReplicatedStorage.Shared.Random.DeterministicRng)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ServerScriptService.World.WorldConfig)
local Fixtures = require(script.Parent.SpawnFixtures)

type IngredientId = Types.IngredientId
type Harness = SpawnModel.Harness
type Recipe = {
	Id: string,
	Ingredients: { string },
}
type Action = "SEEK" | "CLAIM" | "ALTAR" | "CRAFT_COMPLETE"
type Bot = {
	userId: number,
	tieRank: number,
	position: Vector3,
	bag: { IngredientId },
	recipes: { Recipe },
	recipeIndex: number,
	action: Action,
	nextAt: number,
	pendingId: string?,
	pendingGeneration: number?,
	pendingPosition: Vector3?,
	craftFace: number?,
	completed: number,
	oneAt: number?,
	twoAt: number?,
	rawClaims: number,
	altarVisits: number,
	distanceTraveled: number,
	stopped: boolean,
}

export type Options = {
	seed: number,
	playerCount: number,
	craftChannelTicks: number?,
	altarFaceCount: number?,
	craftOpenTick: number?,
	altarDetour: boolean?,
	allowAltar: boolean?,
}
export type PlayerResult = {
	userId: number,
	completed: number,
	oneAt: number?,
	twoAt: number?,
	rawClaims: number,
	altarVisits: number,
	distanceTraveled: number,
}
export type Result = {
	players: { PlayerResult },
	everyTypeSupplied: boolean,
	claimContentionLosses: number,
	faceBusyRejections: number,
	explicitAltarRetryEvents: number,
	futureReservations: number,
	faceBusyRetryTravelSeconds: number,
	transitionAt: number,
}

export type AltarAttempt = { userId: number, atTick: number }
export type AltarAttemptResult = { userId: number, atTick: number, reason: "STARTED" | "FACE_BUSY" }
export type AltarProbeOptions = {
	seed: number,
	faceCount: number,
	initialBusyUntilTick: number?,
	tieOrderUserIds: { number }?,
	attempts: { AltarAttempt },
}
export type AltarProbeResult = {
	attempts: { AltarAttemptResult },
	winners: { number },
	craftStarts: number,
	faceBusyRejections: number,
	futureReservations: number,
}

local function requirePositive(value: number?, name: string): number
	if
		value == nil
		or value ~= value
		or value == math.huge
		or value == -math.huge
		or value <= 0
	then
		error("TODO8_JOURNEY_CONFIG_MISSING_OR_INVALID:" .. name)
	end
	return value
end

local function requireNonnegative(value: number?, name: string): number
	if value == nil or value ~= value or value == math.huge or value == -math.huge or value < 0 then
		error("TODO8_JOURNEY_CONFIG_MISSING_OR_INVALID:" .. name)
	end
	return value
end

local TICKS_PER_SECOND = requirePositive(RoundConfig.TicksPerSecond, "Round.TicksPerSecond")
local WALK_SPEED = requirePositive(
	PlayerJourney.Movement.WalkSpeedStudsPerSecond,
	"PlayerJourney.Movement.WalkSpeedStudsPerSecond"
)
local PICKUP_CLAIM_TICKS = requireNonnegative(
	PlayerJourney.Collection.PickupClaimTicks,
	"PlayerJourney.Collection.PickupClaimTicks"
)
local CRAFT_CHANNEL_TICKS =
	requirePositive(PlayerJourney.Altar.ChannelTicks, "PlayerJourney.Altar.ChannelTicks")
local START_LOCK_TICKS = requirePositive(
	PlayerJourney.Altar.StartLockBeforeTransitionTicks,
	"PlayerJourney.Altar.StartLockBeforeTransitionTicks"
)
local SUPPLY_OBSERVATION_TICKS =
	requirePositive(Items.Spawn.ExhaustedRetryTicks, "Items.Spawn.ExhaustedRetryTicks")
local CRAFT_OPEN_AT = RoundConfig.Seconds.Phase1Opening
local TRANSITION_AT = RoundConfig.Seconds.Phase1Opening
	+ RoundConfig.Seconds.Phase1Main
	+ RoundConfig.Seconds.Phase1Frenzy
local CRAFT_CLOSE_AT = TRANSITION_AT - START_LOCK_TICKS / TICKS_PER_SECOND

local Journey = {}

local function parseIngredient(value: string): IngredientId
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
	error("TODO8_JOURNEY_INGREDIENT_INVALID:" .. value)
end

local function contains(bag: { IngredientId }, ingredient: IngredientId): boolean
	for _, held in bag do
		if held == ingredient then
			return true
		end
	end
	return false
end

local function removeOne(bag: { IngredientId }, ingredient: IngredientId)
	for index, held in bag do
		if held == ingredient then
			table.remove(bag, index)
			return
		end
	end
	error("TODO8_JOURNEY_RESERVED_INPUT_MISSING:" .. ingredient)
end

local function recipeReady(bot: Bot): boolean
	local recipe = bot.recipes[bot.recipeIndex]
	if recipe == nil then
		return false
	end
	return contains(bot.bag, parseIngredient(recipe.Ingredients[1]))
		and contains(bot.bag, parseIngredient(recipe.Ingredients[2]))
end

local function nextNeededIngredient(bot: Bot): IngredientId?
	local recipe = bot.recipes[bot.recipeIndex]
	if recipe == nil then
		return nil
	end
	local first = parseIngredient(recipe.Ingredients[1])
	if not contains(bot.bag, first) then
		return first
	end
	local second = parseIngredient(recipe.Ingredients[2])
	if not contains(bot.bag, second) then
		return second
	end
	return nil
end

local function seededTieRanks(playerCount: number, seed: number): { [number]: number }
	local ordered = Fixtures.roster(playerCount)
	local rng = DeterministicRng.new(seed)
	for index = #ordered, 2, -1 do
		local swapIndex = rng:nextInteger(1, index)
		ordered[index], ordered[swapIndex] = ordered[swapIndex], ordered[index]
	end
	local ranks: { [number]: number } = {}
	for rank, userId in ordered do
		ranks[userId] = rank
	end
	return ranks
end

local function makeBots(playerCount: number, seed: number): { Bot }
	local bots: { Bot } = {}
	local ranks = seededTieRanks(playerCount, seed)
	for index, userId in Fixtures.roster(playerCount) do
		local firstIndex = ((index - 1) % #Recipes.Catalog) + 1
		local secondIndex = ((index + 4) % #Recipes.Catalog) + 1
		table.insert(bots, {
			userId = userId,
			tieRank = ranks[userId],
			position = WorldConfig.Altar.Center,
			bag = {},
			recipes = { Recipes.Catalog[firstIndex], Recipes.Catalog[secondIndex] },
			recipeIndex = 1,
			action = "SEEK",
			nextAt = 0,
			pendingId = nil,
			pendingGeneration = nil,
			pendingPosition = nil,
			craftFace = nil,
			completed = 0,
			oneAt = nil,
			twoAt = nil,
			rawClaims = 0,
			altarVisits = 0,
			distanceTraveled = 0,
			stopped = false,
		})
	end
	return bots
end

local function playerPositions(bots: { Bot }): { SpawnModel.PlayerPosition }
	local positions: { SpawnModel.PlayerPosition } = {}
	for _, bot in bots do
		table.insert(positions, { userId = bot.userId, position = bot.position })
	end
	return positions
end

local function nextBot(bots: { Bot }): Bot?
	local selected: Bot? = nil
	for _, bot in bots do
		if
			not bot.stopped
			and bot.completed < 2
			and (
				selected == nil
				or bot.nextAt < (selected :: Bot).nextAt
				or (
					bot.nextAt == (selected :: Bot).nextAt
					and (
						bot.tieRank < (selected :: Bot).tieRank
						or (
							bot.tieRank == (selected :: Bot).tieRank
							and bot.userId < (selected :: Bot).userId
						)
					)
				)
			)
		then
			selected = bot
		end
	end
	return selected
end

local function altarFaces(count: number): { Vector3 }
	local faces: { Vector3 } = {}
	for index = 1, count do
		local authored = WorldConfig.Faces[index]
		local angle = math.rad(authored.AngleDegrees)
		table.insert(
			faces,
			WorldConfig.Altar.Center
				+ Vector3.new(math.cos(angle), 0, math.sin(angle))
					* WorldConfig.Altar.FaceRadius
		)
	end
	return faces
end

local function firstFreeFace(faceBusyUntil: { number }, now: number): number?
	for index, busyUntil in faceBusyUntil do
		if busyUntil <= now then
			return index
		end
	end
	return nil
end

local function nearestFreeFace(
	faces: { Vector3 },
	faceBusyUntil: { number },
	now: number,
	position: Vector3
): (number?, number)
	local selectedIndex: number? = nil
	local selectedDistance = math.huge
	for index, facePosition in faces do
		if faceBusyUntil[index] <= now then
			local distance = (facePosition - position).Magnitude
			if distance < selectedDistance then
				selectedIndex = index
				selectedDistance = distance
			end
		end
	end
	return selectedIndex, selectedDistance
end

local function probeTieRanks(options: AltarProbeOptions): { [number]: number }
	local ordered: { number } = {}
	local seen: { [number]: boolean } = {}
	for _, attempt in options.attempts do
		if not seen[attempt.userId] then
			seen[attempt.userId] = true
			table.insert(ordered, attempt.userId)
		end
	end
	if options.tieOrderUserIds ~= nil then
		ordered = table.clone(options.tieOrderUserIds)
	else
		table.sort(ordered)
		local rng = DeterministicRng.new(options.seed)
		for index = #ordered, 2, -1 do
			local swapIndex = rng:nextInteger(1, index)
			ordered[index], ordered[swapIndex] = ordered[swapIndex], ordered[index]
		end
	end
	local ranks: { [number]: number } = {}
	for rank, userId in ordered do
		ranks[userId] = rank
	end
	for userId in seen do
		Fixtures.expect(ranks[userId] ~= nil, "altar probe tie order covers every user")
	end
	return ranks
end

function Journey.probeAltarAdmissions(options: AltarProbeOptions): AltarProbeResult
	Fixtures.expect(
		options.faceCount >= 1 and options.faceCount <= WorldConfig.Contract.altarFaceCount,
		"altar probe face count"
	)
	local attempts = table.clone(options.attempts)
	local ranks = probeTieRanks(options)
	table.sort(attempts, function(left, right)
		if left.atTick ~= right.atTick then
			return left.atTick < right.atTick
		end
		local leftRank = ranks[left.userId]
		local rightRank = ranks[right.userId]
		return leftRank < rightRank
	end)
	local initialBusyUntilTick = options.initialBusyUntilTick or 0
	local busyUntil: { number } = {}
	for index = 1, options.faceCount do
		busyUntil[index] = initialBusyUntilTick
	end
	local results: { AltarAttemptResult } = {}
	local winners: { number } = {}
	local busyRejections = 0
	for _, attempt in attempts do
		local faceIndex = firstFreeFace(busyUntil, attempt.atTick)
		if faceIndex == nil then
			busyRejections += 1
			table.insert(
				results,
				{ userId = attempt.userId, atTick = attempt.atTick, reason = "FACE_BUSY" }
			)
		else
			busyUntil[faceIndex] = attempt.atTick + CRAFT_CHANNEL_TICKS
			table.insert(winners, attempt.userId)
			table.insert(
				results,
				{ userId = attempt.userId, atTick = attempt.atTick, reason = "STARTED" }
			)
		end
	end
	return {
		attempts = results,
		winners = winners,
		craftStarts = #winners,
		faceBusyRejections = busyRejections,
		futureReservations = 0,
	}
end

local function everyTypePresent(snapshot: SpawnModel.Snapshot): boolean
	for _, count in snapshot.typeCounts do
		if count < 1 then
			return false
		end
	end
	return true
end

local function applyPhaseBoundaries(
	harness: Harness,
	seed: number,
	roster: { number },
	now: number,
	mainApplied: boolean,
	frenzyApplied: boolean
): (boolean, boolean)
	if not mainApplied and now >= CRAFT_OPEN_AT then
		Fixtures.expect(
			harness.applyRound({
				phase = "Phase1Main",
				roundId = 1,
				seed = seed,
				rosterUserIds = roster,
				activeRosterUserIds = roster,
			}, CRAFT_OPEN_AT).ok,
			"journey main boundary"
		)
		mainApplied = true
	end
	local frenzyAt = RoundConfig.Seconds.Phase1Opening + RoundConfig.Seconds.Phase1Main
	if not frenzyApplied and now >= frenzyAt then
		Fixtures.expect(
			harness.applyRound({
				phase = "Phase1Frenzy",
				roundId = 1,
				seed = seed,
				rosterUserIds = roster,
				activeRosterUserIds = roster,
			}, frenzyAt).ok,
			"journey frenzy boundary"
		)
		frenzyApplied = true
	end
	return mainApplied, frenzyApplied
end

function Journey.run(options: Options): Result
	local craftChannelTicks = options.craftChannelTicks or CRAFT_CHANNEL_TICKS
	local craftChannel = craftChannelTicks / TICKS_PER_SECOND
	local faceCount = options.altarFaceCount or WorldConfig.Contract.altarFaceCount
	local craftOpenAt = (options.craftOpenTick or RoundConfig.Ticks.Phase1Opening)
		/ TICKS_PER_SECOND
	local allowAltar = options.allowAltar ~= false
	Fixtures.expect(craftChannelTicks > 0, "journey channel option")
	Fixtures.expect(faceCount >= 1 and faceCount <= #WorldConfig.Faces, "journey face count")

	local roster = Fixtures.roster(options.playerCount)
	local harness = SpawnModel.new({
		seed = options.seed,
		sockets = Fixtures.authoredSockets(),
		altarPosition = WorldConfig.Altar.Center,
	})
	local bots = makeBots(options.playerCount, options.seed)
	local faces = altarFaces(faceCount)
	local faceAvailableAt: { number } = {}
	for index = 1, faceCount do
		faceAvailableAt[index] = 0
	end
	local contentionLosses = 0
	local faceBusyRejections = 0
	local explicitAltarRetryEvents = 0
	local faceBusyRetryTravel = 0
	local everyTypeSupplied = true
	local mainApplied = false
	local frenzyApplied = false
	harness.setPlayers(playerPositions(bots))
	Fixtures.start(harness, options.playerCount, "Phase1Opening", 0)
	everyTypeSupplied = everyTypeSupplied and everyTypePresent(harness.snapshot())

	while true do
		local bot = nextBot(bots)
		if bot == nil or bot.nextAt > TRANSITION_AT then
			break
		end
		mainApplied, frenzyApplied = applyPhaseBoundaries(
			harness,
			options.seed,
			roster,
			bot.nextAt,
			mainApplied,
			frenzyApplied
		)
		harness.setPlayers(playerPositions(bots))
		Fixtures.expect(harness.step(bot.nextAt).ok, "journey event step")

		if bot.action == "SEEK" then
			if recipeReady(bot) then
				if not allowAltar then
					bot.stopped = true
				else
					local selectedFace = faces[1]
					local selectedDistance = (selectedFace - bot.position).Magnitude
					for index = 2, #faces do
						local distance = (faces[index] - bot.position).Magnitude
						if
							(options.altarDetour == true and distance > selectedDistance)
							or (options.altarDetour ~= true and distance < selectedDistance)
						then
							selectedFace = faces[index]
							selectedDistance = distance
						end
					end
					bot.pendingPosition = selectedFace
					bot.distanceTraveled += selectedDistance
					bot.nextAt += selectedDistance / WALK_SPEED
					bot.action = "ALTAR"
				end
			else
				local needed = nextNeededIngredient(bot)
				if needed == nil or #bot.bag >= Items.BagSlots then
					bot.stopped = true
				else
					local nearest = nil
					local nearestDistance = math.huge
					for _, pickup in harness.snapshot().pickups do
						if pickup.ingredientId == needed then
							local distance = (pickup.position - bot.position).Magnitude
							if
								distance < nearestDistance
								or (
									distance == nearestDistance
									and nearest ~= nil
									and pickup.id < nearest.id
								)
							then
								nearest = pickup
								nearestDistance = distance
							end
						end
					end
					if nearest == nil then
						bot.nextAt += SUPPLY_OBSERVATION_TICKS / TICKS_PER_SECOND
					else
						bot.pendingId = nearest.id
						bot.pendingGeneration = nearest.generation
						bot.pendingPosition = nearest.position
						bot.distanceTraveled += nearestDistance
						bot.nextAt += nearestDistance / WALK_SPEED
						bot.action = "CLAIM"
					end
				end
			end
		elseif bot.action == "CLAIM" then
			local pickupId = bot.pendingId
			local generation = bot.pendingGeneration
			local position = bot.pendingPosition
			if pickupId == nil or generation == nil or position == nil then
				error("TODO8_JOURNEY_PENDING_CLAIM_INVALID")
			end
			bot.position = position
			harness.setPlayers(playerPositions(bots))
			local claim = harness.claim(bot.userId, pickupId, generation, position, bot.nextAt)
			if claim.ok and claim.receipt ~= nil then
				table.insert(bot.bag, claim.receipt.grant.ingredientId)
				bot.rawClaims += 1
			else
				contentionLosses += 1
			end
			bot.pendingId = nil
			bot.pendingGeneration = nil
			bot.pendingPosition = nil
			bot.action = "SEEK"
			bot.nextAt += PICKUP_CLAIM_TICKS / TICKS_PER_SECOND
		elseif bot.action == "ALTAR" then
			local arrivalPosition = bot.pendingPosition
			if arrivalPosition == nil then
				error("TODO8_JOURNEY_ALTAR_ARRIVAL_INVALID")
			end
			bot.position = arrivalPosition
			if bot.nextAt < craftOpenAt then
				bot.nextAt = craftOpenAt
				explicitAltarRetryEvents += 1
			elseif bot.nextAt > CRAFT_CLOSE_AT then
				bot.stopped = true
			else
				local selectedFace, selectedDistance =
					nearestFreeFace(faces, faceAvailableAt, bot.nextAt, bot.position)
				if selectedFace == nil then
					faceBusyRejections += 1
					explicitAltarRetryEvents += 1
					local nearestIndex = 1
					local nearestDistance = (faces[1] - bot.position).Magnitude
					for index = 2, #faces do
						local distance = (faces[index] - bot.position).Magnitude
						if distance < nearestDistance then
							nearestIndex = index
							nearestDistance = distance
						end
					end
					local retryPosition: Vector3
					if #faces == 1 then
						if (bot.position - WorldConfig.Altar.Center).Magnitude < 0.001 then
							retryPosition = faces[1]
						else
							retryPosition = WorldConfig.Altar.Center
						end
					else
						retryPosition = faces[(nearestIndex % #faces) + 1]
					end
					local retryDistance = (retryPosition - bot.position).Magnitude
					local retryTravel = retryDistance / WALK_SPEED
					bot.distanceTraveled += retryDistance
					bot.nextAt += retryTravel
					bot.pendingPosition = retryPosition
					faceBusyRetryTravel += retryTravel
				elseif selectedDistance > 0.001 then
					bot.distanceTraveled += selectedDistance
					bot.nextAt += selectedDistance / WALK_SPEED
					bot.pendingPosition = faces[selectedFace]
				else
					faceAvailableAt[selectedFace] = bot.nextAt + craftChannel
					bot.craftFace = selectedFace
					bot.altarVisits += 1
					bot.nextAt += craftChannel
					bot.action = "CRAFT_COMPLETE"
				end
			end
		elseif bot.action == "CRAFT_COMPLETE" then
			local recipe = bot.recipes[bot.recipeIndex]
			removeOne(bot.bag, parseIngredient(recipe.Ingredients[1]))
			removeOne(bot.bag, parseIngredient(recipe.Ingredients[2]))
			bot.completed += 1
			if bot.completed == 1 then
				bot.oneAt = bot.nextAt
			else
				bot.twoAt = bot.nextAt
			end
			bot.recipeIndex += 1
			bot.craftFace = nil
			bot.action = "SEEK"
		end
		everyTypeSupplied = everyTypeSupplied and everyTypePresent(harness.snapshot())
	end

	mainApplied, frenzyApplied = applyPhaseBoundaries(
		harness,
		options.seed,
		roster,
		TRANSITION_AT,
		mainApplied,
		frenzyApplied
	)
	Fixtures.expect(mainApplied and frenzyApplied, "journey phase boundaries")
	Fixtures.expect(
		harness.applyRound({
			phase = "Transition",
			roundId = 1,
			seed = options.seed,
			rosterUserIds = roster,
			activeRosterUserIds = roster,
		}, TRANSITION_AT).ok,
		"journey transition"
	)

	local players: { PlayerResult } = {}
	for _, bot in bots do
		table.insert(players, {
			userId = bot.userId,
			completed = bot.completed,
			oneAt = bot.oneAt,
			twoAt = bot.twoAt,
			rawClaims = bot.rawClaims,
			altarVisits = bot.altarVisits,
			distanceTraveled = bot.distanceTraveled,
		})
	end
	return {
		players = players,
		everyTypeSupplied = everyTypeSupplied,
		claimContentionLosses = contentionLosses,
		faceBusyRejections = faceBusyRejections,
		explicitAltarRetryEvents = explicitAltarRetryEvents,
		futureReservations = 0,
		faceBusyRetryTravelSeconds = faceBusyRetryTravel,
		transitionAt = TRANSITION_AT,
	}
end

return table.freeze(Journey)
