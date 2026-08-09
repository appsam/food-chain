--!strict

local tests = require(script.Parent.CraftingFirstFailMatrix)
local studioTests = require(script.Parent.CraftingStudioProductionCase)

local all = table.clone(tests)
for _, testCase in studioTests do
	table.insert(all, testCase)
end

return table.freeze({ name = "crafting", tests = all })
