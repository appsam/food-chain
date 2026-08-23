--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

type WorldBuilder = { rebuild: () -> Instance }
type InputService = { start: () -> RemoteEvent }
type RoundService = { start: () -> () }
type SpawnService = { start: () -> () }
type InventoryService = { start: () -> () }
type CraftingService = { start: () -> () }
type CombatService = { start: () -> () }
type ScoreService = { start: () -> () }
type RewardService = { start: () -> () }
type ProfileBinding = { key: string, ownerToken: string }
type GadgetOperation = {
	opId: string,
	roundId: number,
	economySeq: number,
	gadgetId: string,
	stockBefore: number,
	cooldownBefore: number,
	cooldownAfter: number,
	status: string,
}
type ProfileData = {
	coins: number,
	namedStock: { [string]: number },
	lastCommittedEconomySeq: number,
	gadgetCooldowns: { [string]: number },
	pendingGadgetOps: { [string]: GadgetOperation },
	roundSettlements: { [string]: string },
}
type ProfileStore = {
	seed: (self: ProfileStore, string, string, ProfileData) -> (),
	read: (self: ProfileStore, string) -> unknown,
	compareUpdate: (self: ProfileStore, unknown) -> unknown,
}
type GadgetHarness = { seedPlayer: (number, string, string, string) -> () }
type VirtualInventory = {
	port: unknown,
	seed: (number, { { itemId: string } }) -> (),
}
type GadgetDependencies = {
	profileStore: ProfileStore,
	profileBinding: (Player) -> ProfileBinding,
	failureHarness: (number, number, string) -> (GadgetHarness, ProfileStore, string),
}
type GadgetService = { start: (GadgetDependencies) -> () }

local function startStudioPersistence()
	if not RunService:IsStudio() then
		return
	end
	local services = ServerScriptService:WaitForChild("Services")
	local support = ServerScriptService:WaitForChild("Tests"):WaitForChild("Support")
	local DataService = require(services:WaitForChild("DataService"))
	local LocalAtomicUpdateBackend = require(support:WaitForChild("LocalAtomicUpdateBackend"))
	local dataService = DataService.new({
		backend = LocalAtomicUpdateBackend.new({ environment = "studio-runtime" }),
		environment = "studio-runtime",
	})
	DataService.bindLifecycle(dataService, Players.PlayerRemoving, function(callback: () -> ())
		game:BindToClose(callback)
	end)
	local function loadPlayer(player: Player)
		dataService:load(player.UserId)
	end
	Players.PlayerAdded:Connect(loadPlayer)
	for _, player in Players:GetPlayers() do
		loadPlayer(player)
	end
end

local startupOrder: { string } = {
	"Services",
	"World",
	"Combat",
	"Score",
	"Inventory",
	"Spawn",
	"Crafting",
	"Gadgets",
	"Rewards",
}

local function studioGadgetDependencies(): GadgetDependencies
	if not RunService:IsStudio() then
		error("GADGET_PROFILE_STORE_NOT_CONFIGURED")
	end
	local support = ServerScriptService:WaitForChild("Tests"):WaitForChild("Support")
	local VirtualProfileStore = require(support:WaitForChild("VirtualProfileStore"))
	local VirtualGadgetInventory = require(support:WaitForChild("VirtualGadgetInventory"))
	local GadgetModel = require(game:GetService("ReplicatedStorage").Shared.Gadgets.GadgetModel)
	local store = VirtualProfileStore.new()
	local bindings: { [number]: ProfileBinding } = {}
	local function profileBinding(player: Player): ProfileBinding
		local existing = bindings[player.UserId]
		if existing ~= nil then
			return existing
		end
		local binding = {
			key = `player:{player.UserId}`,
			ownerToken = HttpService:GenerateGUID(false),
		}
		store:seed(binding.key, binding.ownerToken, {
			coins = 200,
			namedStock = { SealCharm = 3, ThiefGlove = 3, DecoyOffering = 3, PushPlate = 3 },
			lastCommittedEconomySeq = 0,
			gadgetCooldowns = {},
			pendingGadgetOps = {},
			roundSettlements = {},
		})
		bindings[player.UserId] = binding
		return binding
	end
	local function failureHarness(
		roundId: number,
		userId: number,
		gadgetId: string
	): (GadgetHarness, ProfileStore, string)
		local fixtureStore = VirtualProfileStore.new()
		local key = `failure:{roundId}:{userId}`
		local token = HttpService:GenerateGUID(false)
		fixtureStore:seed(key, token, {
			coins = 200,
			namedStock = { SealCharm = 2, ThiefGlove = 2, DecoyOffering = 2, PushPlate = 2 },
			lastCommittedEconomySeq = 0,
			gadgetCooldowns = {},
			pendingGadgetOps = {},
			roundSettlements = {},
		})
		local inventory: VirtualInventory = VirtualGadgetInventory.new()
		inventory.seed(userId, { { itemId = "raw-a" }, { itemId = "raw-b" }, { itemId = "raw-c" } })
		local model = GadgetModel.new(fixtureStore, roundId, inventory.port)
		model.seedPlayer(userId, key, token, gadgetId)
		return model, fixtureStore, key
	end
	return {
		profileStore = store,
		profileBinding = profileBinding,
		failureHarness = failureHarness,
	}
end

local function startBoundary(boundary: string): ()
	if boundary == "Services" then
		local servicesFolder = ServerScriptService:WaitForChild("Services")
		local roundModuleScript = servicesFolder:WaitForChild("RoundService")
		if not roundModuleScript:IsA("ModuleScript") then
			error("ROUND_SERVICE_MODULE_INVALID")
		end
		local loadedRoundService = require(roundModuleScript)
		if type(loadedRoundService) ~= "table" or type(loadedRoundService.start) ~= "function" then
			error("ROUND_SERVICE_EXPORT_INVALID")
		end
		local roundService: RoundService = loadedRoundService
		roundService.start()

		local moduleScript = servicesFolder:WaitForChild("InputService")
		if not moduleScript:IsA("ModuleScript") then
			error("INPUT_SERVICE_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.start) ~= "function" then
			error("INPUT_SERVICE_EXPORT_INVALID")
		end
		local service: InputService = loaded
		service.start()
	elseif boundary == "Inventory" then
		local servicesFolder = ServerScriptService:WaitForChild("Services")
		local moduleScript = servicesFolder:WaitForChild("InventoryService")
		if not moduleScript:IsA("ModuleScript") then
			error("INVENTORY_SERVICE_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.start) ~= "function" then
			error("INVENTORY_SERVICE_EXPORT_INVALID")
		end
		local service: InventoryService = loaded
		service.start()
	elseif boundary == "World" then
		local worldFolder = ServerScriptService:WaitForChild("World")
		local moduleScript = worldFolder:WaitForChild("WorldBuilder")
		if not moduleScript:IsA("ModuleScript") then
			error("WORLD_BUILDER_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.rebuild) ~= "function" then
			error("WORLD_BUILDER_EXPORT_INVALID")
		end
		local builder: WorldBuilder = loaded
		builder.rebuild()
	elseif boundary == "Combat" then
		local servicesFolder = ServerScriptService:WaitForChild("Services")
		local moduleScript = servicesFolder:WaitForChild("CombatService")
		if not moduleScript:IsA("ModuleScript") then
			error("COMBAT_SERVICE_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.start) ~= "function" then
			error("COMBAT_SERVICE_EXPORT_INVALID")
		end
		local service: CombatService = loaded
		service.start()
	elseif boundary == "Score" then
		local servicesFolder = ServerScriptService:WaitForChild("Services")
		local moduleScript = servicesFolder:WaitForChild("ScoreService")
		if not moduleScript:IsA("ModuleScript") then
			error("SCORE_SERVICE_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.start) ~= "function" then
			error("SCORE_SERVICE_EXPORT_INVALID")
		end
		local service: ScoreService = loaded
		service.start()
	elseif boundary == "Spawn" then
		local servicesFolder = ServerScriptService:WaitForChild("Services")
		local moduleScript = servicesFolder:WaitForChild("SpawnService")
		if not moduleScript:IsA("ModuleScript") then
			error("SPAWN_SERVICE_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.start) ~= "function" then
			error("SPAWN_SERVICE_EXPORT_INVALID")
		end
		local service: SpawnService = loaded
		service.start()
	elseif boundary == "Crafting" then
		local servicesFolder = ServerScriptService:WaitForChild("Services")
		local moduleScript = servicesFolder:WaitForChild("CraftingService")
		if not moduleScript:IsA("ModuleScript") then
			error("CRAFTING_SERVICE_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.start) ~= "function" then
			error("CRAFTING_SERVICE_EXPORT_INVALID")
		end
		local service: CraftingService = loaded
		service.start()
	elseif boundary == "Gadgets" then
		local servicesFolder = ServerScriptService:WaitForChild("Services")
		local moduleScript = servicesFolder:WaitForChild("GadgetService")
		if not moduleScript:IsA("ModuleScript") then
			error("GADGET_SERVICE_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.start) ~= "function" then
			error("GADGET_SERVICE_EXPORT_INVALID")
		end
		local service: GadgetService = loaded
		service.start(studioGadgetDependencies())
	elseif boundary == "Rewards" then
		local servicesFolder = ServerScriptService:WaitForChild("Services")
		local moduleScript = servicesFolder:WaitForChild("RewardService")
		if not moduleScript:IsA("ModuleScript") then
			error("REWARD_SERVICE_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.start) ~= "function" then
			error("REWARD_SERVICE_EXPORT_INVALID")
		end
		local service: RewardService = loaded
		service.start()
	end
end

startStudioPersistence()

for _, boundary in ipairs(startupOrder) do
	startBoundary(boundary)
end
