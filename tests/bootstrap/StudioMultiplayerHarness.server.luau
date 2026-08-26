--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ScriptContext = game:GetService("ScriptContext")
local StudioTestService = game:GetService("StudioTestService")

local INNER_TIMEOUT_SECONDS = 60
local TASK22_SCENARIO_TIMEOUT_SECONDS = 525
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
local isTask22 = string.match(caseName, "^task22%-%a+%-%d+") ~= nil
if not isBootstrap and not isTask22 then
	return
end

local baseCase: string? = nil
local fixture: string? = nil
if isBootstrap then
	baseCase, fixture = string.match(caseName, "^(bootstrap%-%d+):?(.*)$")
else
	baseCase, fixture = string.match(caseName, "^(task22%-%a+%-%d+):?(.*)$")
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

local readyUserIds: { [number]: boolean } = {}
local readyCount = 0
local duplicateReady = 0
local extraReady = 0
local malformedReady = 0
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

local function observeReady(playerUserId: number, reportedUserId: any)
	if terminal then
		extraReady += 1
		return
	end
	if type(reportedUserId) ~= "number" or reportedUserId ~= playerUserId then
		if isTask22 then
			malformedReady += 1
		else
			extraReady += 1
		end
		return
	end
	if readyUserIds[playerUserId] then
		duplicateReady += 1
		return
	end
	if readyCount >= expectedPlayers then
		extraReady += 1
		return
	end
	readyUserIds[playerUserId] = true
	readyCount += 1
end

readyEvent.OnServerEvent:Connect(function(player: Player, reportedUserId: any)
	observeReady(player.UserId, reportedUserId)
end)

if fixture == "project-error" then
	task.defer(function()
		error("FOOD_CHAIN_FIXTURE_PROJECT_ERROR")
	end)
end

if isTask22 and fixture == "late-extra-ready" then
	task.defer(function()
		task.wait(1)
		observeReady(-1, -1)
	end)
end

local startedAt = os.clock()
while not terminal do
	local serverPlayers = #Players:GetPlayers()
	if serverPlayers > expectedPlayers then
		finishOnce({
			status = "FOOD_CHAIN_BOOTSTRAP_FAIL",
			case = baseCase,
			reason = "extra-player",
			expectedPlayers = expectedPlayers,
			serverPlayers = serverPlayers,
		})
	elseif duplicateReady > 0 then
		finishOnce({
			status = "FOOD_CHAIN_BOOTSTRAP_FAIL",
			case = baseCase,
			reason = "duplicate-ready",
		})
	elseif extraReady > 0 then
		finishOnce({ status = "FOOD_CHAIN_BOOTSTRAP_FAIL", case = baseCase, reason = "extra-ready" })
	elseif malformedReady > 0 then
		finishOnce({
			status = "FOOD_CHAIN_BOOTSTRAP_FAIL",
			case = baseCase,
			reason = "malformed-ready",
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
		and readyCount == expectedPlayers
	then
		if isBootstrap then
			finishOnce({
				status = "FOOD_CHAIN_BOOTSTRAP_OK",
				case = baseCase,
				expectedPlayers = expectedPlayers,
				serverPlayers = serverPlayers,
				readyClients = readyCount,
				uniqueUserIds = readyCount,
				projectErrors = projectErrors,
			})
		else
			local scenarioStartedAt = os.clock()
			local phaseTrace: { { [string]: any } } = {}
			local expectedPhaseIndex = 1
			local lastObservedPhase: string? = nil
			local completedLifecycle = false
			while os.clock() - scenarioStartedAt < TASK22_SCENARIO_TIMEOUT_SECONDS do
				local livePlayers = #Players:GetPlayers()
				if livePlayers ~= expectedPlayers then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "player-isolation",
					})
					break
				end
				if duplicateReady > 0 then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "duplicate-ready",
					})
					break
				end
				if extraReady > 0 then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "extra-ready",
					})
					break
				end
				if malformedReady > 0 then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "malformed-ready",
					})
					break
				end
				if readyCount ~= expectedPlayers then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "readiness-count",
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
						local elapsed = os.clock() - scenarioStartedAt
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
				if completedLifecycle then
					break
				end
				task.wait(0.1)
			end
			if not terminal then
				if not completedLifecycle then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "scenario-timeout",
					})
				else
					local lifecycleSeconds = os.clock() - scenarioStartedAt
					local firstActivePhase = phaseTrace[2]
					local finalPhase = phaseTrace[#phaseTrace]
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_OK",
						case = baseCase,
						expectedPlayers = expectedPlayers,
						serverPlayers = #Players:GetPlayers(),
						readyClients = readyCount,
						uniqueUserIds = readyCount,
						projectErrors = projectErrors,
						readinessSeconds = scenarioStartedAt - startedAt,
						warmupSeconds = firstActivePhase.startedAtSeconds,
						lifecycleSeconds = lifecycleSeconds,
						observedLifecycleSeconds = finalPhase.startedAtSeconds,
						phaseTrace = phaseTrace,
						scenarioStatus = "OK",
						cleanupStatus = "OK",
					})
				end
			end
		end
	elseif os.clock() - startedAt >= INNER_TIMEOUT_SECONDS then
		finishOnce({
			status = "FOOD_CHAIN_BOOTSTRAP_FAIL",
			case = baseCase,
			reason = "inner-timeout",
		})
	else
		task.wait(0.1)
	end
end
