--!strict

local tests = {}

for _, moduleScript in ipairs({
	script.Parent.ActionMapCases,
	script.Parent.CameraCases,
	script.Parent.IntentCases,
	script.Parent.JumpTouchCases,
	script.Parent.LifecycleServerCases,
}) do
	local cases = require(moduleScript)
	for _, testCase in cases do
		table.insert(tests, testCase)
	end
end

return table.freeze({
	name = "input",
	tests = tests,
})
