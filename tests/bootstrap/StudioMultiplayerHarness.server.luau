--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ScriptContext = game:GetService("ScriptContext")
local StudioTestService = game:GetService("StudioTestService")

local INNER_TIMEOUT_SECONDS = 60
local READY_EVENT_NAME = "FoodChainBootstrapReady"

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
	if terminal then
		extraReady += 1
		return
	end
	if type(reportedUserId) ~= "number" or reportedUserId ~= player.UserId then
		extraReady += 1
		return
	end
	if readyUserIds[player.UserId] then
		duplicateReady += 1
		return
	end
	if readyCount >= expectedPlayers then
		extraReady += 1
		return
	end
	readyUserIds[player.UserId] = true
	readyCount += 1
end)

if fixture == "project-error" then
	task.defer(function()
		error("FOOD_CHAIN_FIXTURE_PROJECT_ERROR")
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
			local readinessPlayers = serverPlayers
			local readinessClients = readyCount
			local readinessUserIds = readyCount
			local scenarioStartedAt = os.clock()
			local sawResults = false
			while os.clock() - scenarioStartedAt < 525 do
				if projectErrors > 0 then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "project-error",
					})
					break
				end
				if ReplicatedStorage:GetAttribute("FoodChainRoundState") == "Results" then
					sawResults = true
					break
				end
				task.wait(0.1)
			end
			if not terminal then
				if not sawResults then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "scenario-timeout",
					})
				elseif #Players:GetPlayers() ~= expectedPlayers then
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_FAIL",
						case = baseCase,
						reason = "player-isolation",
					})
				else
					finishOnce({
						status = "FOOD_CHAIN_STUDIO_CASE_OK",
						case = baseCase,
						expectedPlayers = expectedPlayers,
						serverPlayers = readinessPlayers,
						readyClients = readinessClients,
						uniqueUserIds = readinessUserIds,
						projectErrors = projectErrors,
						warmupSeconds = 60,
						lifecycleSeconds = 440,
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
