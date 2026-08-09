--!strict

local Players = game:GetService("Players")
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
				local playerSnapshot = nil
				for _, candidate in inventory.snapshot().players do
					if candidate.userId == player.UserId then
						playerSnapshot = candidate
					end
				end
				if playerSnapshot == nil then
					error("TODO10_STUDIO_CHOICE_PLAYER_MISSING")
				end
				Support.equal(playerSnapshot.pendingChoice, nil, "production choice clears pending")
				Support.equal(#playerSnapshot.active, 2, "production choice keeps two active")
				Support.equal(playerSnapshot.convertedCoins, 0, "production choice no refund")
				finalActive[index] = table.clone(playerSnapshot.active)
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
}

return table.freeze(tests)
