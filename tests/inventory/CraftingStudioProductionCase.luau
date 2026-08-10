--!strict

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local CraftingService = require(ServerScriptService.Services.CraftingService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local RoundService = require(ServerScriptService.Services.RoundService)
local AltarWorldQuery = require(ServerScriptService.World.AltarWorldQuery)
local Support = require(script.Parent.InventoryMatrixSupport)

local function waitUntil(label: string, seconds: number, predicate: () -> boolean)
	local deadline = os.clock() + seconds
	repeat
		if predicate() then
			return
		end
		task.wait()
	until os.clock() >= deadline
	error("TODO10_STUDIO_TIMEOUT:" .. label)
end

local function players(): { Player }
	waitUntil("four players", 60, function(): boolean
		return #Players:GetPlayers() == 4
	end)
	local result = Players:GetPlayers()
	table.sort(result, function(left: Player, right: Player): boolean
		return left.UserId < right.UserId
	end)
	return result
end

local function pickup(inventory, userId: number, sequence: number, ingredientId: string)
	local request = Support.pickup(
		userId,
		sequence,
		ingredientId :: any,
		`TODO10-STUDIO-{userId}-{sequence}`,
		Workspace:GetServerTimeNow()
	)
	request.roundId = inventory.snapshot().roundId
	Support.expect(inventory.preparePickup(request).ok, "studio seed prepare")
	Support.expect(
		inventory.commitPickup(request, if sequence % 2 == 1 then 1 else 2).ok,
		"studio seed commit"
	)
end

local function consumePair(inventory, userId: number, recipeId: string, index: number)
	local reserved, reservation = inventory.reserveCraft(
		userId,
		1,
		2,
		inventory.snapshot().roundId,
		`studio-seed-{userId}-{index}`,
		Workspace:GetServerTimeNow()
	)
	Support.expect(reserved.ok and reservation ~= nil, "studio seed reserve")
	Support.expect(
		inventory.consumeCraft(
			reservation :: any,
			recipeId :: any,
			`studio-seed-consume-{userId}-{index}`,
			Workspace:GetServerTimeNow()
		).ok,
		"studio seed consume"
	)
end

local function playerSnapshot(inventory, userId: number)
	for _, candidate in inventory.snapshot().players do
		if candidate.userId == userId then
			return candidate
		end
	end
	error(`TODO10_STUDIO_PLAYER_SNAPSHOT_MISSING:{userId}`)
end

local function inputIdentity(inventory, userId: number): string
	local snapshot = playerSnapshot(inventory, userId)
	local tokens = {}
	for slotId = 1, 2 do
		local slot = snapshot.slots[slotId]
		local item = slot.item
		if item == nil then
			table.insert(tokens, `{slotId}:nil:{slot.version}`)
		else
			table.insert(
				tokens,
				`{slotId}:{item.itemId}:{item.ingredientId}:{item.state}:{item.version}:{slot.version}`
			)
		end
	end
	return table.concat(tokens, "|")
end

local function recipeRequest(
	inventory,
	player: Player,
	recipeId: string,
	faceId: number,
	sequence: number
)
	local snapshot = playerSnapshot(inventory, player.UserId)
	return {
		recipeId = recipeId,
		faceId = faceId,
		slotA = 1,
		slotB = 2,
		slotAVersion = snapshot.slots[1].version,
		slotBVersion = snapshot.slots[2].version,
		sequence = sequence,
	}
end

local tests = {
	{
		name = "studio-four-client-production-crafting-boundary",
		class = "happy",
		run = function(seed: number)
			local clients = players()
			CraftingService.stop()
			InventoryService.stop()
			RoundService.stop()
			local round = RoundService.startForStudioTests({
				seed = seed,
				durations = {
					Intermission = 0.15,
					Phase1Opening = 120,
					Phase1Main = 120,
					Phase1Frenzy = 120,
					Transition = 120,
					Phase2 = 120,
					Results = 120,
				},
			})
			InventoryService.start()
			CraftingService.start()
			waitUntil("phase1 opening", 10, function(): boolean
				return round.snapshot().phase == "Phase1Opening"
			end)
			local inventory = InventoryService.getActiveHarness()
			local crafting = CraftingService.getActiveHarness()
			if inventory == nil or crafting == nil then
				error("TODO10_STUDIO_PRODUCTION_HARNESS_MISSING")
			end

			local recipes = {
				{ id = "Turtle", ingredients = { "Shell", "Berry" } },
				{ id = "Brute", ingredients = { "Meat", "Bone" } },
				{ id = "Tracker", ingredients = { "Eye", "Tail" } },
				{ id = "Swift", ingredients = { "Wing", "Tail" } },
			}
			local worldRoot = AltarWorldQuery.root()
			if worldRoot == nil then
				error("TODO10_STUDIO_WORLD_ROOT_MISSING")
			end
			for index, player in clients do
				pickup(inventory, player.UserId, 1, "Claw")
				pickup(inventory, player.UserId, 2, "Fang")
				consumePair(inventory, player.UserId, "Predator", 1)
				pickup(inventory, player.UserId, 3, "Fang")
				pickup(inventory, player.UserId, 4, "Venom")
				consumePair(inventory, player.UserId, "Serpent", 2)
				pickup(inventory, player.UserId, 5, recipes[index].ingredients[1])
				pickup(inventory, player.UserId, 6, recipes[index].ingredients[2])
				local face = AltarWorldQuery.face(worldRoot, index)
				local character = player.Character or player.CharacterAdded:Wait()
				Support.expect(face ~= nil and face:IsA("BasePart"), "studio face")
				character:PivotTo((face :: BasePart).CFrame + Vector3.new(0, 3, 0))
			end

			local command = Instance.new("RemoteEvent")
			command.Name = "FoodChainTodo10CraftCommand"
			command:SetAttribute("OwnedBy", "Todo10CraftingProductionTest")
			command.Parent = ReplicatedStorage
			local readyClients: { [number]: boolean } = {}
			local acknowledgements: { [number]: boolean } = {}
			local results: { [number]: { [string]: any } } = {}
			local choiceResults: { [number]: { [string]: any } } = {}
			local connection = command.OnServerEvent:Connect(function(player: Player, verb, payload)
				if verb == "ready" then
					readyClients[player.UserId] = true
				elseif verb == "sent" then
					acknowledgements[player.UserId] = true
				elseif verb == "result" and type(payload) == "table" then
					if payload.reason == "CRAFT_STARTED" then
						results[player.UserId] = payload
					else
						choiceResults[player.UserId] = payload
					end
				end
			end)
			waitUntil("four client listeners ready", 10, function(): boolean
				local count = 0
				for _, player in clients do
					if readyClients[player.UserId] then
						count += 1
					end
				end
				return count == 4
			end)
			local startTicks: { [number]: number } = {}
			for index, player in clients do
				local snapshot = nil
				for _, candidate in inventory.snapshot().players do
					if candidate.userId == player.UserId then
						snapshot = candidate
					end
				end
				if snapshot == nil then
					error("TODO10_STUDIO_PLAYER_SNAPSHOT_MISSING")
				end
				command:FireClient(player, {
					recipeId = recipes[index].id,
					faceId = index,
					slotA = 1,
					slotB = 2,
					slotAVersion = snapshot.slots[1].version,
					slotBVersion = snapshot.slots[2].version,
					sequence = 1,
				})
			end
			waitUntil("four client intents", 10, function(): boolean
				local count = 0
				for _, player in clients do
					if acknowledgements[player.UserId] and results[player.UserId] ~= nil then
						count += 1
					end
				end
				return count == 4
			end)
			for _, player in clients do
				Support.equal(
					results[player.UserId].reason,
					"CRAFT_STARTED",
					"production boundary start"
				)
				startTicks[player.UserId] = results[player.UserId].completeTick - 150
			end
			Support.equal(#crafting.snapshot().faces, 4, "four occupied faces")
			waitUntil("four exact completions", 5, function(): boolean
				return crafting.snapshot().completionCount == 4
			end)

			local choices = { "Active1", "Active2", "New", "Active1" }
			local destroyedBefore = inventory.snapshot().destroyedCombinationCount
			for index, player in clients do
				command:FireClient(player, {
					kind = "choice",
					choice = choices[index],
					sequence = 2,
				})
			end
			waitUntil("four production choices", 10, function(): boolean
				local count = 0
				for _, player in clients do
					if choiceResults[player.UserId] ~= nil then
						count += 1
					end
				end
				return count == 4
			end)
			local finalActive = {}
			for index, player in clients do
				local choiceResult = choiceResults[player.UserId]
				Support.expect(
					choiceResult.ok,
					`mixed production choice:{player.UserId}:{tostring(choiceResult.reason)}`
				)
				local playerState = nil
				for _, candidate in inventory.snapshot().players do
					if candidate.userId == player.UserId then
						playerState = candidate
					end
				end
				if playerState == nil then
					error("TODO10_STUDIO_CHOICE_PLAYER_MISSING")
				end
				Support.equal(playerState.pendingChoice, nil, "production choice clears pending")
				Support.equal(#playerState.active, 2, "production choice keeps two active")
				Support.equal(playerState.convertedCoins, 0, "production choice no refund")
				finalActive[index] = table.clone(playerState.active)
			end
			Support.equal(
				inventory.snapshot().destroyedCombinationCount,
				destroyedBefore + 4,
				"production choices destroy exactly one each"
			)
			connection:Disconnect()
			command:Destroy()
			return {
				runtime = "real Roblox Studio four-client",
				boundary = "client RemoteEvent -> CraftingService -> CraftingModel -> InventoryModel",
				serverPlayers = #clients,
				readyClients = #clients,
				uniqueUserIds = #clients,
				occupiedFaces = 4,
				completionCount = crafting.snapshot().completionCount,
				productionBoundaryCalls = ReplicatedStorage:GetAttribute(
					"FoodChainCraftBoundaryCalls"
				),
				startTicks = startTicks,
				choices = choices,
				finalActive = finalActive,
				destroyedChoices = 4,
				refunds = 0,
			}
		end,
	},
	{
		name = "studio-four-client-production-crafting-failure-surfaces",
		class = "failure",
		run = function(seed: number)
			local clients = players()
			CraftingService.stop()
			InventoryService.stop()
			RoundService.stop()
			local round = RoundService.startForStudioTests({
				seed = seed,
				durations = {
					Intermission = 0.15,
					Phase1Opening = 120,
					Phase1Main = 120,
					Phase1Frenzy = 120,
					Transition = 120,
					Phase2 = 120,
					Results = 120,
				},
			})
			InventoryService.start()
			CraftingService.start()
			waitUntil("failure phase1 opening", 10, function(): boolean
				return round.snapshot().phase == "Phase1Opening"
			end)
			local inventory = InventoryService.getActiveHarness()
			local crafting = CraftingService.getActiveHarness()
			if inventory == nil or crafting == nil then
				error("TODO10_STUDIO_PRODUCTION_HARNESS_MISSING")
			end

			local recipes = {
				{ id = "Turtle", ingredients = { "Shell", "Berry" } },
				{ id = "Brute", ingredients = { "Meat", "Bone" } },
				{ id = "Tracker", ingredients = { "Eye", "Tail" } },
				{ id = "Swift", ingredients = { "Wing", "Tail" } },
			}
			local worldRoot = AltarWorldQuery.root()
			if worldRoot == nil then
				error("TODO10_STUDIO_WORLD_ROOT_MISSING")
			end
			for index, player in clients do
				if index == 4 then
					pickup(inventory, player.UserId, 1, "Claw")
					pickup(inventory, player.UserId, 2, "Fang")
					consumePair(inventory, player.UserId, "Predator", 1)
					pickup(inventory, player.UserId, 3, "Fang")
					pickup(inventory, player.UserId, 4, "Venom")
					consumePair(inventory, player.UserId, "Serpent", 2)
				end
				pickup(inventory, player.UserId, 10 + index * 2, recipes[index].ingredients[1])
				pickup(inventory, player.UserId, 11 + index * 2, recipes[index].ingredients[2])
				local face = AltarWorldQuery.face(worldRoot, index)
				local character = player.Character or player.CharacterAdded:Wait()
				Support.expect(face ~= nil and face:IsA("BasePart"), "failure studio face")
				character:PivotTo((face :: BasePart).CFrame + Vector3.new(0, 3, 0))
			end

			local command = Instance.new("RemoteEvent")
			command.Name = "FoodChainTodo10CraftCommand"
			command:SetAttribute("OwnedBy", "Todo10CraftingFailureTest")
			command.Parent = ReplicatedStorage
			local readyClients: { [number]: boolean } = {}
			local sentCounts: { [number]: number } = {}
			local moved: { [number]: { [string]: boolean } } = {}
			local resultEvents: { [number]: { { [string]: any } } } = {}
			local connection = command.OnServerEvent:Connect(function(player: Player, verb, payload)
				if verb == "ready" then
					readyClients[player.UserId] = true
				elseif verb == "sent" then
					sentCounts[player.UserId] = (sentCounts[player.UserId] or 0) + 1
				elseif verb == "moved" and type(payload) == "string" then
					moved[player.UserId] = moved[player.UserId] or {}
					moved[player.UserId][payload] = true
				elseif verb == "result" and type(payload) == "table" then
					resultEvents[player.UserId] = resultEvents[player.UserId] or {}
					table.insert(resultEvents[player.UserId], payload)
				end
			end)
			waitUntil("failure four client listeners ready", 10, function(): boolean
				for _, player in clients do
					if not readyClients[player.UserId] then
						return false
					end
				end
				return true
			end)

			local function send(player: Player, payload): { [string]: any }
				local beforeSent = sentCounts[player.UserId] or 0
				local events = resultEvents[player.UserId] or {}
				resultEvents[player.UserId] = events
				local beforeResults = #events
				command:FireClient(player, payload)
				waitUntil("production client intent result", 5, function(): boolean
					return (sentCounts[player.UserId] or 0) > beforeSent and #events > beforeResults
				end)
				return events[#events]
			end

			local function move(player: Player, label: string, target: CFrame)
				moved[player.UserId] = moved[player.UserId] or {}
				command:FireClient(player, { kind = "move", label = label, cframe = target })
				waitUntil("production client physical move", 5, function(): boolean
					return moved[player.UserId][label] == true
				end)
			end

			-- Physical range exit crosses the real client -> character -> Heartbeat cancellation path.
			CraftingService.setLocalTickForStudioTests(100)
			local rangePlayer = clients[1]
			local rangeIdentity = inputIdentity(inventory, rangePlayer.UserId)
			local rangeStart =
				send(rangePlayer, recipeRequest(inventory, rangePlayer, "Turtle", 1, 1))
			Support.equal(rangeStart.reason, "CRAFT_STARTED", "range production start")
			local rangeChannel = crafting.snapshot().channels[rangePlayer.UserId]
			Support.equal(rangeChannel.leaseExpiresTick, 280, "range face lease exact deadline")
			local rangeFace = AltarWorldQuery.face(worldRoot, 1) :: BasePart
			move(rangePlayer, "range-exit", rangeFace.CFrame + Vector3.new(80, 3, 0))
			waitUntil("physical range cancellation", 5, function(): boolean
				return crafting.snapshot().channels[rangePlayer.UserId] == nil
			end)
			Support.equal(
				inputIdentity(inventory, rangePlayer.UserId),
				rangeIdentity,
				"range identity restore"
			)
			move(rangePlayer, "range-return", rangeFace.CFrame + Vector3.new(0, 3, 0))

			-- Actual KillPlane contact cancels without death or cooldown reset and relocates after one second.
			CraftingService.setLocalTickForStudioTests(200)
			local voidPlayer = clients[2]
			local voidIdentity = inputIdentity(inventory, voidPlayer.UserId)
			local voidCharacter = voidPlayer.Character :: Model
			local humanoid = voidCharacter:FindFirstChildOfClass("Humanoid") :: Humanoid
			local healthBefore = humanoid.Health
			local cooldownDeadline = Workspace:GetServerTimeNow() + 37
			voidPlayer:SetAttribute("FoodChainCooldownDeadline", cooldownDeadline)
			Support.equal(
				send(voidPlayer, recipeRequest(inventory, voidPlayer, "Brute", 2, 1)).reason,
				"CRAFT_STARTED",
				"void production start"
			)
			local killPlane = CollectionService:GetTagged("KillPlane")[1]
			Support.expect(
				killPlane ~= nil and killPlane:IsA("BasePart"),
				"KillPlane tagged surface"
			)
			local voidStartedAt = os.clock()
			move(voidPlayer, "kill-plane-contact", (killPlane :: BasePart).CFrame)
			waitUntil("KillPlane relocation scheduled", 5, function(): boolean
				return crafting.snapshot().relocations[voidPlayer.UserId] ~= nil
			end)
			Support.equal(
				inputIdentity(inventory, voidPlayer.UserId),
				voidIdentity,
				"void identity restore"
			)
			Support.equal(humanoid.Health, healthBefore, "void no death")
			Support.equal(
				voidPlayer:GetAttribute("FoodChainCooldownDeadline"),
				cooldownDeadline,
				"void cooldown absolute"
			)
			local safeAnchor = nil
			local safeDistance = math.huge
			for _, candidate in CollectionService:GetTagged("SectorSafeAnchor") do
				if candidate:IsA("BasePart") then
					local distance = (candidate.Position - (killPlane :: BasePart).Position).Magnitude
					if distance < safeDistance then
						safeAnchor = candidate
						safeDistance = distance
					end
				end
			end
			waitUntil("void exact one-second relocation", 2, function(): boolean
				local root = voidCharacter:FindFirstChild("HumanoidRootPart")
				return root ~= nil
					and root:IsA("BasePart")
					and safeAnchor ~= nil
					and (root.Position - (safeAnchor :: BasePart).Position).Magnitude < 8
			end)
			local voidElapsed = os.clock() - voidStartedAt
			Support.expect(voidElapsed >= 0.95 and voidElapsed <= 1.75, "void relocation +1s")
			CraftingService.setLocalTickForStudioTests(260)
			Support.expect(
				crafting.snapshot().relocations[voidPlayer.UserId].completed,
				"void tick completion"
			)

			-- One hostile cancellation grants exactly one eight-second protection token.
			CraftingService.setLocalTickForStudioTests(300)
			local hostilePlayer = clients[3]
			local hostileIdentity = inputIdentity(inventory, hostilePlayer.UserId)
			local hostileStart =
				send(hostilePlayer, recipeRequest(inventory, hostilePlayer, "Tracker", 3, 1))
			Support.equal(hostileStart.reason, "CRAFT_STARTED", "hostile production start")
			Support.equal(
				crafting.snapshot().channels[hostilePlayer.UserId].leaseExpiresTick,
				480,
				"hostile lease exact"
			)
			local hostileFace = AltarWorldQuery.face(worldRoot, 3) :: BasePart
			move(hostilePlayer, "hostile-shove-one", hostileFace.CFrame + Vector3.new(4, 3, 0))
			local hostileCanceled = CraftingService.notifyHostileDisplacement(hostilePlayer, true)
			Support.equal(hostileCanceled.reason, "CRAFT_CANCELED_HOSTILE", "hostile cancels first")
			Support.equal(
				crafting.snapshot().protectionUntil[hostilePlayer.UserId],
				780,
				"hostile token eight seconds"
			)
			Support.equal(
				inputIdentity(inventory, hostilePlayer.UserId),
				hostileIdentity,
				"hostile identity restore"
			)
			CraftingService.setLocalTickForStudioTests(301)
			local protectedStart =
				send(hostilePlayer, recipeRequest(inventory, hostilePlayer, "Tracker", 3, 2))
			Support.equal(protectedStart.reason, "CRAFT_STARTED", "protected next craft starts")
			Support.expect(
				crafting.snapshot().channels[hostilePlayer.UserId].protected,
				"next craft consumes protection"
			)
			Support.equal(
				crafting.snapshot().protectionUntil[hostilePlayer.UserId],
				nil,
				"one token consumed"
			)
			move(hostilePlayer, "hostile-shove-two", hostileFace.CFrame + Vector3.new(-4, 3, 0))
			local ignored = CraftingService.notifyHostileDisplacement(hostilePlayer, true)
			Support.equal(ignored.reason, "DISPLACEMENT_IGNORED", "protected displacement ignored")
			Support.expect(
				crafting.snapshot().channels[hostilePlayer.UserId] ~= nil,
				"protected channel survives"
			)
			CraftingService.setLocalTickForStudioTests(302)
			Support.equal(
				send(hostilePlayer, { kind = "cancel" }).reason,
				"CRAFT_CANCELED",
				"explicit production cancel"
			)
			Support.equal(
				crafting.snapshot().reacquireAt[hostilePlayer.UserId],
				377,
				"reacquire exact deadline"
			)
			CraftingService.setLocalTickForStudioTests(376)
			Support.equal(
				send(hostilePlayer, recipeRequest(inventory, hostilePlayer, "Tracker", 3, 3)).reason,
				"CRAFT_REACQUIRE_DELAY",
				"early reacquire rejected"
			)
			CraftingService.setLocalTickForStudioTests(377)
			Support.equal(
				send(hostilePlayer, recipeRequest(inventory, hostilePlayer, "Tracker", 3, 4)).reason,
				"CRAFT_STARTED",
				"exact reacquire accepted"
			)
			Support.equal(
				send(hostilePlayer, { kind = "cancel" }).reason,
				"CRAFT_CANCELED",
				"reacquired cleanup"
			)

			-- Completion-boundary spam cannot consume twice or create a third active slot.
			CraftingService.setLocalTickForStudioTests(700)
			local disconnectPlayer = clients[4]
			local consumedBefore = #inventory.snapshot().consumedItemIds
			local spamRequest = recipeRequest(inventory, disconnectPlayer, "Swift", 4, 1)
			Support.equal(
				send(disconnectPlayer, spamRequest).reason,
				"CRAFT_STARTED",
				"spam production start"
			)
			Support.equal(
				crafting.snapshot().channels[disconnectPlayer.UserId].leaseExpiresTick,
				880,
				"spam lease exact"
			)
			CraftingService.setLocalTickForStudioTests(850)
			local beforeSpamEvents = #(resultEvents[disconnectPlayer.UserId] or {})
			local beforeSpamSent = sentCounts[disconnectPlayer.UserId] or 0
			command:FireClient(disconnectPlayer, { kind = "spam", request = spamRequest })
			waitUntil("cancel complete spam responses", 5, function(): boolean
				return (sentCounts[disconnectPlayer.UserId] or 0) > beforeSpamSent
					and #(resultEvents[disconnectPlayer.UserId] or {}) >= beforeSpamEvents + 4
			end)
			local pendingSnapshot = playerSnapshot(inventory, disconnectPlayer.UserId)
			Support.expect(pendingSnapshot.pendingChoice ~= nil, "spam leaves one pending new")
			Support.equal(#pendingSnapshot.active, 2, "spam never creates third slot")
			Support.equal(
				#inventory.snapshot().consumedItemIds,
				consumedBefore + 2,
				"spam consumes inputs once"
			)
			Support.equal(pendingSnapshot.convertedCoins, 0, "spam no spurious refund")

			-- Real Player:Kick drives PlayerRemoving; pending new is destroyed before both DNF actives.
			local destroyedBeforeKick = inventory.snapshot().destroyedCombinationCount
			local logBeforeKick = #inventory.snapshot().destroyedCombinationLog
			disconnectPlayer:Kick("TODO10_PENDING_CHOICE_DISCONNECT")
			waitUntil("real Player Kick disconnect", 10, function(): boolean
				return #Players:GetPlayers() == 3
			end)
			waitUntil("disconnect inventory cleanup", 5, function(): boolean
				return inventory.snapshot().destroyedCombinationCount == destroyedBeforeKick + 3
			end)
			local disconnectLog = inventory.snapshot().destroyedCombinationLog
			Support.expect(
				string.find(disconnectLog[logBeforeKick + 1], ":Pending:", 1, true) ~= nil,
				"disconnect destroys new first"
			)
			Support.expect(
				string.find(disconnectLog[logBeforeKick + 2], ":Active1:", 1, true) ~= nil,
				"disconnect DNF active1 second"
			)
			Support.expect(
				string.find(disconnectLog[logBeforeKick + 3], ":Active2:", 1, true) ~= nil,
				"disconnect DNF active2 third"
			)
			Support.equal(
				#playerSnapshot(inventory, rangePlayer.UserId).active,
				0,
				"disconnect preserves survivor"
			)

			-- Last legal tick starts and completes exactly; the next tick is locked.
			CraftingService.setLocalTickForStudioTests(12419)
			local lastLegal =
				send(rangePlayer, recipeRequest(inventory, rangePlayer, "Turtle", 1, 2))
			Support.equal(lastLegal.reason, "CRAFT_STARTED", "12419 accepted")
			Support.equal(lastLegal.completeTick, 12569, "12419 completes 12569")
			CraftingService.setLocalTickForStudioTests(12420)
			local firstLocked =
				send(voidPlayer, recipeRequest(inventory, voidPlayer, "Brute", 2, 2))
			Support.equal(firstLocked.reason, "CRAFT_START_LOCKED", "12420 rejected")
			CraftingService.setLocalTickForStudioTests(12569)
			Support.equal(crafting.snapshot().completionCount, 2, "exact completion count")
			Support.equal(
				#playerSnapshot(inventory, rangePlayer.UserId).active,
				1,
				"last legal success once"
			)
			Support.equal(
				inputIdentity(inventory, voidPlayer.UserId),
				voidIdentity,
				"locked start preserves inputs"
			)
			inventory.assertConservation()

			-- A fresh production round proves phase-transition cancellation and raw conversion.
			CraftingService.stop()
			InventoryService.stop()
			RoundService.stop()
			local phaseRound = RoundService.startForStudioTests({
				seed = seed + 1,
				durations = {
					Intermission = 0.05,
					Phase1Opening = 0.2,
					Phase1Main = 0.2,
					Phase1Frenzy = 0.2,
					Transition = 120,
					Phase2 = 120,
					Results = 120,
				},
			})
			InventoryService.start()
			CraftingService.start()
			waitUntil("phase transition fresh opening", 5, function(): boolean
				return phaseRound.snapshot().phase == "Phase1Opening"
			end)
			local phaseInventory = InventoryService.getActiveHarness()
			local phaseCrafting = CraftingService.getActiveHarness()
			if phaseInventory == nil or phaseCrafting == nil then
				error("TODO10_PHASE_TRANSITION_HARNESS_MISSING")
			end
			pickup(phaseInventory, rangePlayer.UserId, 1, "Shell")
			pickup(phaseInventory, rangePlayer.UserId, 2, "Berry")
			CraftingService.setLocalTickForStudioTests(10)
			Support.equal(
				send(rangePlayer, recipeRequest(phaseInventory, rangePlayer, "Turtle", 1, 1)).reason,
				"CRAFT_STARTED",
				"phaseTransition start"
			)
			Support.equal(rangePlayer.Parent, Players, "phaseTransition reads connected survivor")
			local phaseBefore = playerSnapshot(phaseInventory, rangePlayer.UserId)
			Support.equal(phaseBefore.convertedCoins, 0, "phaseTransition starts without coins")
			Support.equal(
				phaseBefore.slots[1].item.state,
				"ReservedForCraft",
				"phaseTransition raw1 reached production reservation"
			)
			Support.equal(
				phaseBefore.slots[2].item.state,
				"ReservedForCraft",
				"phaseTransition raw2 reached production reservation"
			)
			local phaseStartedAt = phaseRound.snapshot().phaseStartedAt :: number
			Support.expect(phaseRound.step(phaseStartedAt + 0.61).ok, "phaseTransition step")
			Support.equal(phaseRound.snapshot().phase, "Transition", "phaseTransition actual round")
			Support.equal(
				phaseCrafting.snapshot().channels[rangePlayer.UserId],
				nil,
				"phaseTransition cancels channel"
			)
			local phasePlayer = playerSnapshot(phaseInventory, rangePlayer.UserId)
			Support.equal(phasePlayer.convertedCoins, 2, "phaseTransition converts raw <=6")
			Support.equal(phasePlayer.pendingChoice, nil, "phaseTransition no pending")
			Support.equal(#phasePlayer.active, 0, "phaseTransition no discarded active")
			phaseInventory.assertConservation()

			connection:Disconnect()
			command:Destroy()
			return {
				runtime = "real Roblox Studio four-client adversarial",
				boundary = "client RemoteEvent -> CraftingService -> InventoryModel + world/Players",
				serverPlayersStarted = 4,
				readyClients = 4,
				survivors = #Players:GetPlayers(),
				rangeExitIdentity = rangeIdentity,
				voidIdentity = voidIdentity,
				voidElapsed = voidElapsed,
				voidDeaths = 0,
				cooldownDeadline = cooldownDeadline,
				hostileProtectionUntil = 780,
				reacquireAt = 377,
				lastLegalStartTick = 12419,
				lastLegalCompleteTick = 12569,
				firstLockedTick = 12420,
				cancelCompleteSpam = true,
				phaseTransition = true,
				disconnectDestructionOrder = {
					disconnectLog[logBeforeKick + 1],
					disconnectLog[logBeforeKick + 2],
					disconnectLog[logBeforeKick + 3],
				},
				refunds = 0,
			}
		end,
	},
}

return table.freeze(tests)
