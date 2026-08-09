--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")

type TestClass = "happy" | "failure"
type TestCase = {
	name: string,
	class: TestClass,
	run: (seed: number) -> unknown,
}
type Suite = {
	name: string,
	tests: { TestCase },
}

local rawArgs: unknown = StudioTestService:GetTestArgs()
if
	type(rawArgs) ~= "string"
	or (
		string.sub(rawArgs, 1, 6) ~= "todo3:"
		and string.sub(rawArgs, 1, 6) ~= "todo4:"
		and string.sub(rawArgs, 1, 6) ~= "todo5:"
		and string.sub(rawArgs, 1, 6) ~= "todo6:"
		and string.sub(rawArgs, 1, 6) ~= "todo7:"
		and string.sub(rawArgs, 1, 6) ~= "todo9:"
		and string.sub(rawArgs, 1, 7) ~= "todo10:"
	)
then
	return
end

local parts = string.split(rawArgs, ":")
local requestedSuite = parts[2] or "all"
local requestedMode = parts[3] or "all"
local seed = tonumber(parts[4])
local requestedTest = parts[5]
local nonStudioRoundMatrix = requestedSuite == "round" and requestedTest == "nonstudio"
local nonStudioSpawnMatrix = requestedSuite == "spawn" and requestedTest == "nonstudio"
local nonStudioCraftingMatrix = requestedSuite == "crafting" and requestedTest == "nonstudio"

local function selectedByNonStudioMatrix(testName: string): boolean
	if nonStudioRoundMatrix then
		return testName ~= "studio-shortened-happy-round-traverses-normal-edges-once"
			and testName ~= "studio-forged-intents-and-transition-drop-recover"
	elseif nonStudioSpawnMatrix then
		return testName ~= "studio-six-client-supply-happy"
			and testName ~= "studio-six-client-exhausted-socket-failure"
	elseif nonStudioCraftingMatrix then
		return testName ~= "studio-four-client-production-crafting-boundary"
	end
	return false
end

local function finishEarly(reason: string)
	StudioTestService:EndTest({
		status = "FOOD_CHAIN_TESTS_FAIL",
		reason = reason,
		suite = requestedSuite,
		mode = requestedMode,
		seed = seed,
		testCount = 0,
		passed = 0,
		failed = 1,
	})
end

if requestedMode ~= "happy" and requestedMode ~= "failure" and requestedMode ~= "all" then
	finishEarly("TEST_MODE_INVALID")
	return
end
if seed == nil or seed ~= seed or seed == math.huge or seed == -math.huge or seed % 1 ~= 0 then
	finishEarly("TEST_SEED_INVALID")
	return
end

local testsFolder = ServerScriptService:FindFirstChild("Tests")
if testsFolder == nil then
	finishEarly("TEST_ROOT_MISSING")
	return
end

local suiteModules = {
	{ name = "config", parent = "Shared", module = "ConfigSuite" },
	{ name = "decoder", parent = "Shared", module = "DecoderSuite" },
	{ name = "rng", parent = "Shared", module = "RngSuite" },
	{ name = "profile-store", parent = "Server", module = "ProfileStoreSuite" },
	{ name = "world", parent = "Integration", module = "WorldSuite" },
	{ name = "ui", parent = "Integration", module = "UiSuite" },
	{ name = "input", parent = "Input", module = "InputSuite" },
	{ name = "round", parent = "Round", module = "RoundSuite" },
	{ name = "spawn", parent = "Spawn", module = "SpawnSuite" },
	{ name = "inventory", parent = "Inventory", module = "InventorySuite" },
	{ name = "crafting", parent = "Inventory", module = "CraftingSuite" },
}

local results: { unknown } = {}
local selectedSuites: { string } = {}
local testCount = 0
local passed = 0
local failed = 0

local function recordFailure(
	suiteName: string,
	testName: string,
	className: string,
	message: string
)
	testCount += 1
	failed += 1
	table.insert(results, {
		suite = suiteName,
		test = testName,
		class = className,
		status = "FAIL",
		error = message,
	})
end

for _, descriptor in ipairs(suiteModules) do
	if requestedSuite == "all" or requestedSuite == descriptor.name then
		table.insert(selectedSuites, descriptor.name)
		local parent = testsFolder:FindFirstChild(descriptor.parent)
		local moduleScript = if parent then parent:FindFirstChild(descriptor.module) else nil
		if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
			recordFailure(descriptor.name, "suite-load", "harness", "TEST_SUITE_MODULE_MISSING")
		else
			local loadedOk, loadedOrError = pcall(require, moduleScript)
			if not loadedOk then
				recordFailure(descriptor.name, "suite-load", "harness", tostring(loadedOrError))
			else
				local suite = loadedOrError :: Suite
				if
					type(suite) ~= "table"
					or suite.name ~= descriptor.name
					or type(suite.tests) ~= "table"
				then
					recordFailure(
						descriptor.name,
						"suite-shape",
						"harness",
						"TEST_SUITE_SHAPE_INVALID"
					)
				else
					for _, testCase in ipairs(suite.tests) do
						if
							(requestedMode == "all" or requestedMode == testCase.class)
							and (
								requestedTest == nil
								or requestedTest == ""
								or requestedTest == testCase.name
								or selectedByNonStudioMatrix(testCase.name)
							)
						then
							testCount += 1
							local testOk, observableOrError = pcall(testCase.run, seed)
							if testOk then
								passed += 1
								table.insert(results, {
									suite = suite.name,
									test = testCase.name,
									class = testCase.class,
									status = "PASS",
									observable = observableOrError,
								})
							else
								failed += 1
								table.insert(results, {
									suite = suite.name,
									test = testCase.name,
									class = testCase.class,
									status = "FAIL",
									error = tostring(observableOrError),
								})
							end
						end
					end
				end
			end
		end
	end
end

if #selectedSuites == 0 then
	recordFailure(requestedSuite, "suite-filter", "harness", "TEST_SUITE_FILTER_EMPTY")
end
if requestedTest ~= nil and requestedTest ~= "" and testCount == 0 then
	recordFailure(requestedSuite, requestedTest, "harness", "TEST_CASE_FILTER_EMPTY")
end

local status = if failed == 0 and testCount > 0
	then "FOOD_CHAIN_TESTS_OK"
	else "FOOD_CHAIN_TESTS_FAIL"
local report = {
	status = status,
	suite = requestedSuite,
	mode = requestedMode,
	seed = seed,
	testFilter = requestedTest,
	selectedSuites = selectedSuites,
	testCount = testCount,
	passed = passed,
	failed = failed,
	results = results,
}

print("FOOD_CHAIN_TEST_RESULT", status, requestedSuite, requestedMode, seed, passed, failed)
StudioTestService:EndTest(report)
