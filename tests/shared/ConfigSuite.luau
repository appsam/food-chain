--!strict

type Recipe = {
	Id: string,
	Kind: string,
	Ingredients: { string },
	StartupTicks: number,
	RecoveryTicks: number,
	CooldownTicks: number,
	Values: { [string]: number },
}
type CatalogEntry = { Id: string }
type Utility = CatalogEntry & { CooldownTicks: number, Values: { [string]: number } }

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:FindFirstChild("Shared")
if Shared == nil then
	error("CONTRACT_MODULE_MISSING: Shared")
end
local Config = Shared:FindFirstChild("Config")
if Config == nil then
	error("CONTRACT_MODULE_MISSING: Config")
end

local function requireModule(name: string): unknown
	local child = Config:FindFirstChild(name)
	if child == nil or not child:IsA("ModuleScript") then
		error(`CONTRACT_MODULE_MISSING: {name}`)
	end
	return require(child)
end

local Round = requireModule("Round") :: {
	TicksPerSecond: number,
	Seconds: { [string]: number },
	Ticks: { [string]: number },
	secondsToTicksCeil: (number) -> number,
}
local Items = requireModule("Items") :: {
	IngredientIds: { string },
	getSpawnTarget: (number) -> number,
}
local PlayerJourney = requireModule("PlayerJourney") :: {
	Movement: { WalkSpeedStudsPerSecond: number },
	Collection: { PickupClaimTicks: number },
	Altar: {
		ChannelTicks: number,
		StartLockBeforeTransitionTicks: number,
	},
}
local Recipes = requireModule("Recipes") :: {
	Catalog: { Recipe },
	ActiveCount: number,
	PassiveCount: number,
}
local Gadgets = requireModule("Gadgets") :: { Catalog: { CatalogEntry } }
local Combat = requireModule("Combat") :: {
	Utilities: { Utility },
	Spawn: { [string]: number },
	Score: { [string]: number },
}
local Economy = requireModule("Economy") :: {
	Reward: { [string]: number | boolean },
	PaidImpact: { [string]: number },
	calculateBaseReward: (number, number, number, number, number) -> number,
}
local ExternalIds = requireModule("ExternalIds") :: {
	Products: {
		{
			Id: string,
			Enabled: boolean,
			ExternalProductId: number?,
			PromptEnabled: boolean,
			PurchaseUiEnabled: boolean,
		}
	},
}
local Performance = requireModule("Performance") :: {
	Server: { [string]: number },
	Client: { [string]: number },
	Memory: { [string]: number },
	Remote: { [string]: number },
	Network: { [string]: number },
	Samples: { [string]: number },
	Timing: { [string]: number },
}

local function expectEqual(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function findById<T>(catalog: { T }, id: string): T
	for _, entry in ipairs(catalog) do
		local identified = entry :: T & { Id: string }
		if identified.Id == id then
			return entry
		end
	end
	error(`CATALOG_ID_MISSING: {id}`)
end

local tests = {
	{
		name = "catalogs-and-recipes-are-strict",
		class = "happy",
		run = function(_seed: number): unknown
			local ids: { string } = {}
			for _, id in ipairs(Items.IngredientIds) do
				table.insert(ids, id)
			end
			for _, recipe in ipairs(Recipes.Catalog) do
				table.insert(ids, recipe.Id)
				expectEqual(recipe.Kind, "Active", `kind {recipe.Id}`)
				expectEqual(#recipe.Ingredients, 2, `ingredients {recipe.Id}`)
			end
			for _, gadget in ipairs(Gadgets.Catalog) do
				table.insert(ids, gadget.Id)
			end
			for _, utility in ipairs(Combat.Utilities) do
				table.insert(ids, utility.Id)
			end
			local seen: { [string]: boolean } = {}
			for _, id in ipairs(ids) do
				if seen[id] then
					error(`CATALOG_ID_DUPLICATE: {id}`)
				end
				seen[id] = true
			end
			expectEqual(#Recipes.Catalog, 10, "recipe count")
			expectEqual(Recipes.ActiveCount, 10, "active count")
			expectEqual(Recipes.PassiveCount, 0, "passive count")
			return { uniqueIds = #ids, active = 10, passive = 0 }
		end,
	},
	{
		name = "tick-and-active-values-match-contract",
		class = "happy",
		run = function(_seed: number): unknown
			expectEqual(Round.TicksPerSecond, 60, "tick rate")
			local durations =
				{ [0.18] = 11, [0.12] = 8, [0.28] = 17, [0.24] = 15, [2.5] = 150, [3.5] = 210 }
			for seconds, ticks in pairs(durations) do
				expectEqual(Round.secondsToTicksCeil(seconds), ticks, `ticks {seconds}`)
			end
			expectEqual(Round.Seconds.Total, 440, "round seconds")
			expectEqual(Round.Ticks.Total, 26400, "round ticks")
			local expected = {
				Predator = {
					startup = 14,
					recovery = 20,
					cooldown = 540,
					damage = 18,
					distance = 18,
				},
				Serpent = {
					startup = 15,
					recovery = 18,
					cooldown = 600,
					damage = 12,
					poisonTotal = 8,
				},
				Bulwark = {
					startup = 6,
					recovery = 18,
					cooldown = 840,
					mitigation = 0.7,
					releaseDamage = 6,
				},
				Brute = { startup = 30, recovery = 27, cooldown = 720, damage = 16, radius = 9 },
				Raptor = { startup = 9, recovery = 17, cooldown = 540, damage = 15, distance = 22 },
				Tracker = {
					startup = 12,
					recovery = 12,
					cooldown = 960,
					range = 70,
					bonusDamage = 6,
				},
				Turtle = {
					startup = 9,
					recovery = 12,
					cooldown = 1080,
					shield = 24,
					expiryHeal = 8,
				},
				Scavenger = {
					startup = 15,
					recovery = 9,
					cooldown = 1080,
					healTotal = 16,
					ticks = 4,
				},
				Stalker = {
					startup = 12,
					recovery = 12,
					cooldown = 1080,
					range = 80,
					poisonTotal = 6,
				},
				Swift = {
					startup = 6,
					recovery = 6,
					cooldown = 960,
					speedBonus = 0.15,
					dashBonus = 4,
				},
			}
			for id, values in pairs(expected) do
				local recipe = findById(Recipes.Catalog, id)
				expectEqual(recipe.StartupTicks, values.startup, `{id} startup`)
				expectEqual(recipe.RecoveryTicks, values.recovery, `{id} recovery`)
				expectEqual(recipe.CooldownTicks, values.cooldown, `{id} cooldown`)
				for key, value in pairs(values) do
					if key ~= "startup" and key ~= "recovery" and key ~= "cooldown" then
						expectEqual(recipe.Values[key], value, `{id} {key}`)
					end
				end
			end
			return { tickRate = 60, activeValuesChecked = 10 }
		end,
	},
	{
		name = "utilities-spawn-score-and-rewards-match-contract",
		class = "happy",
		run = function(_seed: number): unknown
			expectEqual(#Combat.Utilities, 5, "utility count")
			local utilities = {
				RushBoots = { cooldown = 2100, speedBonus = 0.12, durationTicks = 240 },
				GuardShell = { cooldown = 2400, shield = 15, durationTicks = 240 },
				CleanseHerb = { cooldown = 2700, slowMultiplier = 0.5, durationTicks = 120 },
				RecoveryMeat = {
					cooldown = 2700,
					heal = 15,
					channelTicks = 90,
					speedMultiplier = 0.5,
				},
				SmokeVeil = { cooldown = 2400, durationTicks = 180 },
			}
			for id, values in pairs(utilities) do
				local utility = findById(Combat.Utilities, id)
				expectEqual(utility.CooldownTicks, values.cooldown, `{id} cooldown`)
				for key, value in pairs(values) do
					if key ~= "cooldown" then
						expectEqual(utility.Values[key], value, `{id} {key}`)
					end
				end
			end
			expectEqual(Items.getSpawnTarget(1), 26, "debug spawn clamp")
			expectEqual(Items.getSpawnTarget(6), 26, "six-player spawn")
			expectEqual(Items.getSpawnTarget(8), 32, "eight-player spawn")
			expectEqual(Items.getSpawnTarget(12), 44, "twelve-player spawn")
			expectEqual(PlayerJourney.Movement.WalkSpeedStudsPerSecond, 16, "journey walk speed")
			expectEqual(PlayerJourney.Collection.PickupClaimTicks, 0, "pickup claim interaction")
			expectEqual(PlayerJourney.Altar.ChannelTicks, 150, "altar channel")
			expectEqual(PlayerJourney.Altar.StartLockBeforeTransitionTicks, 180, "altar start lock")
			expectEqual(Combat.Spawn.EnemyDistance, 32, "spawn enemy distance")
			expectEqual(Combat.Spawn.LineOfSightDistance, 55, "spawn los")
			expectEqual(Combat.Score.KnockoutPoints, 2, "ko points")
			expectEqual(Combat.Score.AssistPoints, 1, "assist points")
			local maximum = Economy.calculateBaseReward(10, 2, 3, 30, 6)
			expectEqual(maximum, 95, "calculated maximum")
			expectEqual(Economy.Reward.TheoreticalMaximum, 95, "configured maximum")
			expectEqual(Economy.Reward.EligibleFloor, 30, "eligible floor")
			return { utilities = 5, maximum = maximum, eligibleFloor = 30 }
		end,
	},
	{
		name = "commerce-impact-and-local-rc-budgets-are-locked",
		class = "happy",
		run = function(_seed: number): unknown
			expectEqual(#ExternalIds.Products, 4, "product count")
			for _, product in ipairs(ExternalIds.Products) do
				expectEqual(product.Enabled, false, `{product.Id} enabled`)
				expectEqual(product.ExternalProductId, nil, `{product.Id} id`)
				expectEqual(product.PromptEnabled, false, `{product.Id} prompt`)
				expectEqual(product.PurchaseUiEnabled, false, `{product.Id} ui`)
			end
			expectEqual(
				Economy.PaidImpact.TwoActiveCompletionPercentagePoints,
				8,
				"completion ceiling"
			)
			expectEqual(Economy.PaidImpact.DamagePerActiveMinuteFraction, 0.05, "damage ceiling")
			expectEqual(Economy.PaidImpact.MeanScoreFraction, 0.05, "score ceiling")
			expectEqual(Economy.PaidImpact.WinOddsRatio, 1.15, "odds ceiling")
			expectEqual(Performance.Server.FrameP95Ms, 16.7, "server p95")
			expectEqual(Performance.Server.FrameP99Ms, 33.3, "server p99")
			expectEqual(Performance.Server.FixedStepBacklogTicks, 2, "backlog")
			expectEqual(Performance.Memory.LuaHeapGrowthMiB, 16, "lua heap")
			expectEqual(Performance.Memory.TotalGrowthMiB, 64, "total memory")
			expectEqual(Performance.Remote.InboundP95KiBps, 8, "remote inbound")
			expectEqual(Performance.Remote.OutboundP95KiBps, 24, "remote outbound")
			expectEqual(Performance.Remote.CombinedBurstKiBps, 64, "remote burst")
			expectEqual(Performance.Network.AckP95At50Ms, 180, "50ms ack")
			expectEqual(Performance.Network.AckP95At150Ms, 380, "150ms ack")
			expectEqual(Performance.Network.ConvergenceP99At150Ms, 700, "convergence")
			expectEqual(Performance.Client.DesktopGamepadP95Ms, 25, "desktop p95")
			expectEqual(Performance.Client.PhoneTabletP95Ms, 33.3, "mobile p95")
			expectEqual(Performance.Client.AllP99Ms, 50, "client p99")
			expectEqual(Performance.Samples.Minimum, 1000, "sample minimum")
			expectEqual(Performance.Timing.FullProcessWallSeconds, 615, "studio wall")
			return { products = 4, enabled = 0, budgetsChecked = 15 }
		end,
	},
}

return table.freeze({ name = "config", tests = table.freeze(tests) })
