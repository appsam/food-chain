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
		and string.sub(rawArgs, 1, 7) ~= "todo11:"
		and string.sub(rawArgs, 1, 7) ~= "todo12:"
		and string.sub(rawArgs, 1, 7) ~= "todo13:"
		and string.sub(rawArgs, 1, 7) ~= "todo14:"
		and string.sub(rawArgs, 1, 7) ~= "todo16:"
		and string.sub(rawArgs, 1, 7) ~= "todo17:"
		and string.sub(rawArgs, 1, 7) ~= "todo18:"
		and string.sub(rawArgs, 1, 7) ~= "todo19:"
		and string.sub(rawArgs, 1, 7) ~= "todo21:"
		and string.sub(rawArgs, 1, 7) ~= "todo23:"
	)
then
	return
end

local parts = string.split(rawArgs, ":")
local requestedSuite = parts[2] or "all"
local requestedMode = parts[3] or "all"
local seed = tonumber(parts[4])
local requestedTest = if string.sub(rawArgs, 1, 7) == "todo21:" then nil else parts[5]
local nonStudioRoundMatrix = requestedSuite == "round" and requestedTest == "nonstudio"
local nonStudioSpawnMatrix = requestedSuite == "spawn" and requestedTest == "nonstudio"
local nonStudioCraftingMatrix = requestedSuite == "crafting" and requestedTest == "nonstudio"
local nonStudioCombatMatrix = requestedSuite == "combat" and requestedTest == "nonstudio"
local nonStudioMatchMatrix = requestedSuite == "match" and requestedTest == "nonstudio"
local releaseCatalogMatrix = requestedSuite == "all" and requestedTest == "catalog"
local requestedDevice = parts[11]
local requestedLatencyMs = tonumber(parts[12])

local function selectedByNonStudioMatrix(testName: string): boolean
	if releaseCatalogMatrix then
		return testName ~= "studio-shortened-happy-round-traverses-normal-edges-once"
			and testName ~= "studio-forged-intents-and-transition-drop-recover"
			and testName ~= "studio-six-client-supply-happy"
			and testName ~= "studio-six-client-exhausted-socket-failure"
			and testName ~= "studio-four-client-production-crafting-boundary"
			and testName ~= "studio-four-client-production-crafting-failure-surfaces"
			and testName ~= "studio-two-client-production-combat-happy"
			and testName ~= "studio-two-client-production-combat-failure"
			and testName ~= "studio_six_client_match_surface"
	end
	if nonStudioRoundMatrix then
		return testName ~= "studio-shortened-happy-round-traverses-normal-edges-once"
			and testName ~= "studio-forged-intents-and-transition-drop-recover"
	elseif nonStudioSpawnMatrix then
		return testName ~= "studio-six-client-supply-happy"
			and testName ~= "studio-six-client-exhausted-socket-failure"
	elseif nonStudioCraftingMatrix then
		return testName ~= "studio-four-client-production-crafting-boundary"
			and testName ~= "studio-four-client-production-crafting-failure-surfaces"
	elseif nonStudioCombatMatrix then
		return testName ~= "studio-two-client-production-combat-happy"
			and testName ~= "studio-two-client-production-combat-failure"
	elseif nonStudioMatchMatrix then
		return testName ~= "studio_six_client_match_surface"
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

if
	string.sub(rawArgs, 1, 7) == "todo10:"
	or string.sub(rawArgs, 1, 7) == "todo11:"
	or string.sub(rawArgs, 1, 7) == "todo12:"
	or string.sub(rawArgs, 1, 7) == "todo13:"
	or string.sub(rawArgs, 1, 7) == "todo14:"
	or string.sub(rawArgs, 1, 7) == "todo16:"
	or string.sub(rawArgs, 1, 7) == "todo17:"
	or string.sub(rawArgs, 1, 7) == "todo18:"
	or string.sub(rawArgs, 1, 7) == "todo19:"
	or string.sub(rawArgs, 1, 7) == "todo21:"
	or string.sub(rawArgs, 1, 7) == "todo23:"
then
	local expectedCommit = parts[6]
	local expectedTree = parts[7]
	local expectedPlaceSha = parts[8]
	local expectedPlaceBytes = tonumber(parts[9])
	local expectedAttestation = parts[10]
	local bindingModule = game:GetService("ReplicatedStorage")
		:FindFirstChild("BootstrapBuildBinding")
	if
		expectedCommit == nil
		or expectedTree == nil
		or expectedPlaceSha == nil
		or expectedPlaceBytes == nil
		or expectedAttestation == nil
		or #expectedCommit ~= 40
		or string.find(expectedCommit, "[^0-9a-f]") ~= nil
		or #expectedTree ~= 40
		or string.find(expectedTree, "[^0-9a-f]") ~= nil
		or #expectedPlaceSha ~= 64
		or string.find(expectedPlaceSha, "[^0-9a-f]") ~= nil
		or expectedPlaceBytes % 1 ~= 0
		or expectedPlaceBytes <= 0
		or bindingModule == nil
		or not bindingModule:IsA("ModuleScript")
	then
		finishEarly("BUILD_IDENTITY_MISSING")
		return
	end
	local bindingOk, bindingValue = pcall(require, bindingModule)
	if
		not bindingOk
		or type(bindingValue) ~= "table"
		or bindingValue.schemaVersion ~= 2
		or bindingValue.projectName ~= "FoodChain"
		or bindingValue.sourcesClean ~= true
	then
		finishEarly("BUILD_IDENTITY_MISSING")
		return
	end
	if bindingValue.commitSha ~= expectedCommit then
		finishEarly("BUILD_COMMIT_MISMATCH")
		return
	end
	if bindingValue.treeSha ~= expectedTree then
		finishEarly("BUILD_TREE_MISMATCH")
		return
	end
	local buildIdentityAttestation = table.concat({
		expectedCommit,
		expectedTree,
		expectedPlaceSha,
		tostring(expectedPlaceBytes),
	}, ".")
	if expectedAttestation ~= buildIdentityAttestation then
		finishEarly("BUILD_ATTESTATION_MISMATCH")
		return
	end
end

if releaseCatalogMatrix then
	local validDevice = requestedDevice == "desktop"
		or requestedDevice == "gamepad"
		or requestedDevice == "phone"
		or requestedDevice == "tablet"
	if not validDevice or (requestedLatencyMs ~= 50 and requestedLatencyMs ~= 150) then
		finishEarly("RUNTIME_COORDINATE_INVALID")
		return
	end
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
	{ name = "todo13-round-route", parent = "Shared", module = "Todo13RoundRouteSuite" },
	{ name = "decoder", parent = "Shared", module = "DecoderSuite" },
	{ name = "rng", parent = "Shared", module = "RngSuite" },
	{ name = "profile-store", parent = "Server", module = "ProfileStoreSuite" },
	{ name = "world", parent = "Integration", module = "WorldSuite" },
	{ name = "ui", parent = "Integration", module = "UiSuite" },
	{ name = "purchase-ui", parent = "Integration", module = "PurchaseUiSuite" },
	{ name = "topology", parent = "Integration", module = "TopologySuite" },
	{ name = "presentation", parent = "Integration", module = "PresentationSuite" },
	{ name = "input", parent = "Input", module = "InputSuite" },
	{ name = "round", parent = "Round", module = "RoundSuite" },
	{ name = "spawn", parent = "Spawn", module = "SpawnSuite" },
	{ name = "inventory", parent = "Inventory", module = "InventorySuite" },
	{ name = "crafting", parent = "Inventory", module = "CraftingSuite" },
	{ name = "gadget-transactions", parent = "Gadgets", module = "GadgetSuite" },
	{ name = "combat", parent = "Combat", module = "CombatSuite" },
	{ name = "match", parent = "Match", module = "MatchSuite" },
	{ name = "ability_pipeline", parent = "Active", module = "ActiveSuite" },
	{ name = "rewards", parent = "Server", module = "RewardSuite" },
	{ name = "persistence", parent = "Server", module = "PersistenceSuite" },
	{ name = "receipts", parent = "Server", module = "MonetizationSuite" },
	{ name = "analytics", parent = "Server", module = "AnalyticsSuite" },
	{ name = "adversarial", parent = "Security", module = "AdversarialSuite" },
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
	device = requestedDevice,
	latencyMs = requestedLatencyMs,
	runtimeWitnessed = releaseCatalogMatrix,
}

print("FOOD_CHAIN_TEST_RESULT", status, requestedSuite, requestedMode, seed, passed, failed)
StudioTestService:EndTest(report)
