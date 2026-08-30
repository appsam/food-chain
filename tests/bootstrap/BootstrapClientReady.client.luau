--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local args = StudioTestService:GetTestArgs()
if
	type(args) ~= "string"
	or (
		string.match(args, "^bootstrap%-%d+") == nil
		and string.match(args, "^task2[23]%-%a+%-%d+") == nil
	)
then
	return
end

local player = Players.LocalPlayer
local readyEvent = ReplicatedStorage:WaitForChild("FoodChainBootstrapReady", 60) :: RemoteEvent?
if readyEvent == nil then
	error("FOOD_CHAIN_READY_EVENT_TIMEOUT")
end

local fixture = tostring(readyEvent:GetAttribute("Fixture") or "")
local caseName = tostring(readyEvent:GetAttribute("Case") or "")
local ordinal = 1
local allPlayers = Players:GetPlayers()
table.sort(allPlayers, function(left: Player, right: Player): boolean
	return left.UserId < right.UserId
end)
for index, candidate in allPlayers do
	if candidate == player then
		ordinal = index
		break
	end
end

local readinessToken = `{caseName}:{fixture}`
if player:GetAttribute("FoodChainBootstrapReadyToken") ~= readinessToken then
	player:SetAttribute("FoodChainBootstrapReadyToken", readinessToken)
	if not (fixture == "missing-ready" and ordinal == 1) and fixture ~= "inner-timeout" then
		readyEvent:FireServer(player.UserId)
	end
	if fixture == "duplicate-ready" and ordinal == 1 then
		readyEvent:FireServer(player.UserId)
	end
	if fixture == "extra-ready" and ordinal == 1 then
		readyEvent:FireServer(player.UserId + 1)
	end
	if ordinal == 1 and fixture == "late-duplicate-ready" then
		task.defer(function()
			task.wait(1)
			readyEvent:FireServer(player.UserId)
		end)
	end
	if ordinal == 1 and fixture == "late-malformed-ready" then
		task.defer(function()
			task.wait(1)
			readyEvent:FireServer("not-a-user-id")
		end)
	end
end

local terminal = readyEvent:GetAttribute("Terminal") == true
if not terminal then
	readyEvent:GetAttributeChangedSignal("Terminal"):Wait()
end
if readyEvent:GetAttribute("Terminal") == true then
	pcall(function()
		if StudioTestService:CanLeaveTest() then
			StudioTestService:LeaveTest()
		end
	end)
end
