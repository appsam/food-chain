--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ScriptContext = game:GetService("ScriptContext")
local StudioTestService = game:GetService("StudioTestService")
local StudioFullRoundGate = require(ReplicatedStorage.Shared.Net.StudioFullRoundGate)
local Task22ReadinessContract = require(script.Parent:WaitForChild("Task22ReadinessContract"))
local Task22ReadinessContractSuite =
	require(script.Parent:WaitForChild("Task22ReadinessContractSuite"))

local READY_EVENT_NAME = "FoodChainBootstrapReady"
local TASK22_PHASE_ORDER = {
	"Intermission",
	"Phase1Opening",
	"Phase1Main",
	"Phase1Frenzy",
	"Transition",
	"Phase2",
	"Results",
	"WAITING_FOR_6",
}

local rawArgs = StudioTestService:GetTestArgs()
local caseName = if type(rawArgs) == "string" then rawArgs else ""
if type(rawArgs) == "table" then
	local args = rawArgs :: { [any]: any }
	caseName = tostring(args.case or args[1] or "")
end

local isBootstrap = string.match(caseName, "^bootstrap%-%d+") ~= nil
local isSharedFullRound = string.match(caseName, "^task2[23]%-%a+%-%d+") ~= nil
if not isBootstrap and not isSharedFullRound then
	return
end

local baseCase: string? = nil
local fixture: string? = nil
if isBootstrap then
	baseCase, fixture = string.match(caseName, "^(bootstrap%-%d+):?(.*)$")
else
	baseCase, fixture = string.match(caseName, "^(task2[23]%-%a+%-%d+):?(.*)$")
end
baseCase = baseCase or caseName
fixture = fixture or ""
local expectedPlayers = tonumber(string.match(baseCase, "%-(%d+)$"))
if expectedPlayers == nil then
	error(`FOOD_CHAIN_BAD_TEST_CASE: {caseName}`)
end

local readyEvent = Instance.new("RemoteEvent")
readyEvent.Name = READY_EVENT_NAME
readyEvent:SetAttribute("Case", baseCase)
readyEvent:SetAttribute("Fixture", fixture)
readyEvent:SetAttribute("ExpectedPlayers", expectedPlayers)
readyEvent.Parent = ReplicatedStorage

local readiness = Task22ReadinessContract.new(expectedPlayers)
local projectErrors = 0
local endTestCount = 0
local terminal = false

local function finishOnce(payload: { [string]: any })
	if terminal then
		return
	end
	terminal = true
	endTestCount += 1
	readyEvent:SetAttribute("Terminal", true)
	readyEvent:SetAttribute("EndTestCount", endTestCount)
	print("FOOD_CHAIN_HARNESS_TERMINAL", payload.status, caseName)
	StudioTestService:EndTest(payload)
end

ScriptContext.Error:Connect(function(message: string, _stackTrace: string, source: Instance?)
	if source == script or (source ~= nil and source:IsDescendantOf(game)) then
		projectErrors += 1
		warn("FOOD_CHAIN_PROJECT_ERROR", message)
	end
end)

readyEvent.OnServerEvent:Connect(function(player: Player, reportedUserId: any)
	if not terminal then
		readiness.observeEvent({ playerUserId = player.UserId, reportedUserId = reportedUserId })
	end
end)

if fixture == "project-error" then
	task.defer(function()
		error("FOOD_CHAIN_FIXTURE_PROJECT_ERROR")
	end)
end

if isSharedFullRound and fixture == "late-extra-ready" then
	task.defer(function()
		task.wait(1)
		if not terminal then
			readiness.observeEvent({ playerUserId = -1, reportedUserId = -1 })
		end
	end)
end

if isSharedFullRound and fixture == "readiness-contract" then
	local contractResults = Task22ReadinessContractSuite.run(Task22ReadinessContract)
	local failedCases = 0
	for _, result in contractResults do
		if not result.passed then
			failedCases += 1
		end
	end
	finishOnce({
		status = if failedCases == 0
			then "FOOD_CHAIN_TASK22_READINESS_CONTRACT_OK"
			else "FOOD_CHAIN_TASK22_READINESS_CONTRACT_FAIL",
		case = baseCase,
		fixture = fixture,
		failedCases = failedCases,
		results = contractResults,
	})
	return
end

local function legacyReason(reason: Task22ReadinessContract.Reason?): string?
	return if reason == "malformed-ready" and not isSharedFullRound then "extra-ready" else reason
end

local startedAt = os.clock()
while not terminal do
	local serverPlayers = #Players:GetPlayers()
	local readinessFailure =
		legacyReason(readiness.checkReadiness(os.clock() - startedAt, serverPlayers))
	if readinessFailure ~= nil then
		finishOnce({
			status = "FOOD_CHAIN_BOOTSTRAP_FAIL",
			case = baseCase,
			reason = readinessFailure,
			expectedPlayers = expectedPlayers,
			serverPlayers = serverPlayers,
		})
	elseif projectErrors > 0 then
		finishOnce({
			status = "FOOD_CHAIN_BOOTSTRAP_FAIL",
			case = baseCase,
			reason = "project-error",
		})
	elseif
		fixture ~= "extra-player"
		and serverPlayers == expectedPlayers
		and readiness.readyCount() == expectedPlayers
	then
		if isBootstrap then
			finishOnce({
				status = "FOOD_CHAIN_BOOTSTRAP_OK",
				case = baseCase,
				expectedPlayers = expectedPlayers,
				serverPlayers = serverPlayers,
				readyClients = readiness.readyCount(),
				uniqueUserIds = readiness.readyCount(),
				projectErrors = projectErrors,
			})
		else
			local warmupStartedAt = os.clock()
			local warmupGate = StudioFullRoundGate.new(baseCase, os.clock)
			if warmupGate == nil then
				finishOnce({
					status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
					case = baseCase,
					reason = "unsupported-full-round-case",
				})
				continue
			end
			local warmupSeconds = 0
			while not terminal do
				local livePlayers = #Players:GetPlayers()
				local warmupReady, warmupFailure, elapsedWarmup =
					warmupGate.step(livePlayers, readiness.readyCount(), readiness.violation())
				warmupSeconds = elapsedWarmup
				local liveReadinessFailure =
					readiness.checkLifecycle(os.clock() - warmupStartedAt, livePlayers, false)
				if warmupFailure ~= nil or liveReadinessFailure ~= nil then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = warmupFailure or liveReadinessFailure,
					})
					break
				end
				if projectErrors > 0 then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "project-error",
					})
					break
				end
				if warmupReady then
					ReplicatedStorage:SetAttribute(StudioFullRoundGate.ReleaseAttribute, baseCase)
					break
				end
				task.wait(0.1)
			end
			if terminal then
				continue
			end
			local lifecycleStartedAt = os.clock()
			local phaseTrace: { { [string]: any } } = {}
			local expectedPhaseIndex = 1
			local lastObservedPhase: string? = nil
			local completedLifecycle = false
			while not terminal and not completedLifecycle do
				local livePlayers = #Players:GetPlayers()
				local liveReadinessFailure = readiness.checkLifecycle(
					os.clock() - warmupStartedAt,
					livePlayers,
					completedLifecycle
				)
				if liveReadinessFailure ~= nil then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = liveReadinessFailure,
					})
					break
				end
				if projectErrors > 0 then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "project-error",
					})
					break
				end
				local phase = ReplicatedStorage:GetAttribute("FoodChainRoundState")
				if type(phase) == "string" and phase ~= lastObservedPhase then
					lastObservedPhase = phase
					if phase ~= "WAITING_FOR_6" or expectedPhaseIndex ~= 1 then
						if phase ~= TASK22_PHASE_ORDER[expectedPhaseIndex] then
							finishOnce({
								status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
								case = baseCase,
								reason = "phase-sequence",
								phase = phase,
								expectedPhase = TASK22_PHASE_ORDER[expectedPhaseIndex],
							})
							break
						end
						local elapsed = os.clock() - lifecycleStartedAt
						local previous = phaseTrace[#phaseTrace]
						if previous ~= nil then
							local previousStartedAt = previous.startedAtSeconds :: number
							previous.durationSeconds = elapsed - previousStartedAt
						end
						table.insert(phaseTrace, {
							phase = phase,
							startedAtSeconds = elapsed,
							durationSeconds = 0,
						})
						expectedPhaseIndex += 1
						if expectedPhaseIndex > #TASK22_PHASE_ORDER then
							completedLifecycle = true
							break
						end
					end
				end
				task.wait(0.1)
			end
			if not terminal then
				local lifecycleSeconds = os.clock() - lifecycleStartedAt
				local finalPhase = phaseTrace[#phaseTrace]
				finishOnce({
					status = "FOOD_CHAIN_STUDIO_CASE_OK",
					case = baseCase,
					expectedPlayers = expectedPlayers,
					serverPlayers = #Players:GetPlayers(),
					readyClients = readiness.readyCount(),
					uniqueUserIds = readiness.readyCount(),
					projectErrors = projectErrors,
					readinessSeconds = warmupStartedAt - startedAt,
					warmupSeconds = warmupSeconds,
					lifecycleSeconds = lifecycleSeconds,
					observedLifecycleSeconds = finalPhase.startedAtSeconds,
					phaseTrace = phaseTrace,
					scenarioStatus = "OK",
					cleanupStatus = "OK",
				})
			end
		end
	else
		task.wait(0.1)
	end
end
