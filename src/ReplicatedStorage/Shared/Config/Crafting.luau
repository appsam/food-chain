--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Recipes = require(ReplicatedStorage.Shared.Config.Recipes)

local byId: { [string]: { Ingredients: { string } } } = {}
for _, recipe in Recipes.Catalog do
	byId[recipe.Id] = recipe
end

return table.freeze({
	TickRate = 60,
	FaceCount = 4,
	ChannelTicks = 150,
	FaceLeaseTicks = 180,
	VoluntaryReacquireTicks = 75,
	HostileProtectionTicks = 480,
	VoidRelocationTicks = 60,
	LastStartTick = 12419,
	PendingChoiceTicks = 600,
	RecipesById = table.freeze(byId),
})
