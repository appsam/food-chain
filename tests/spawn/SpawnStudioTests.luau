--!strict

local failureTests = require(script.Parent.SpawnStudioFailureTests)
local happyTests = require(script.Parent.SpawnStudioHappyTests)

local tests = {}
for _, source in { happyTests, failureTests } do
	for _, testCase in source do
		table.insert(tests, testCase)
	end
end

return table.freeze(tests)
