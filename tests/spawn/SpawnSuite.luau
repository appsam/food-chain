--!strict

local compassTests = require(script.Parent.SpawnCompassTests)
local failureTests = require(script.Parent.SpawnFailureTests)
local lifecycleTests = require(script.Parent.SpawnLifecycleTests)
local placementTests = require(script.Parent.SpawnPlacementTests)
local simulationTests = require(script.Parent.SpawnSimulationTests)
local studioTests = require(script.Parent.SpawnStudioTests)

local tests = {}
for _, source in
	{
		studioTests,
		placementTests,
		lifecycleTests,
		compassTests,
		failureTests,
		simulationTests,
	}
do
	for _, testCase in source do
		table.insert(tests, testCase)
	end
end

return table.freeze({ name = "spawn", tests = table.freeze(tests) })
