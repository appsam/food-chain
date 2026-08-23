--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local Gadgets = require(ReplicatedStorage.Shared.Config.Gadgets)
local Recipes = require(ReplicatedStorage.Shared.Config.Recipes)

return function()
	assert(Economy.PaidImpact.MatchedSeedCount == 10000, "matched seed count")
	assert(Economy.PaidImpact.TwoActiveCompletionPercentagePoints == 8, "completion threshold")
	assert(Economy.PaidImpact.DamagePerActiveMinuteFraction == 0.05, "damage threshold")
	assert(Economy.PaidImpact.MeanScoreFraction == 0.05, "score threshold")
	assert(Economy.PaidImpact.WinOddsRatio == 1.15, "odds threshold")
	assert(#Recipes.Catalog == 10, "ten Active recipes produce 45 distinct pairs")
	local named = 0
	for _, entry in Gadgets.Catalog do
		if entry.CoinPrice > 0 then
			named += 1
		end
	end
	assert(named == 4, "four named-stock experiments")
end
