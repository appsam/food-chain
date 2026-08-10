--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local args = StudioTestService:GetTestArgs()
if type(args) ~= "string" or string.sub(args, 1, 7) ~= "todo11:" then
	return
end

local parts = string.split(args, ":")
local mode = parts[3]
if mode ~= "happy" and mode ~= "failure" then
	return
end

local player = Players.LocalPlayer
local resultRemote = ReplicatedStorage:WaitForChild("FoodChainGadgetResult") :: RemoteEvent
local requestRemote = ReplicatedStorage:WaitForChild("FoodChainGadgetRequest") :: RemoteEvent
local received = 0
resultRemote.OnClientEvent:Connect(function(result)
	if type(result) == "table" then
		received += 1
		player:SetAttribute(
			"Todo11GadgetResult",
			if result.terminal == true then "OK" else "RUNNING"
		)
	end
end)
player:SetAttribute("Todo11GadgetReady", true)
requestRemote:FireServer({
	economySeq = 1,
	intent = "activate",
	studioMode = mode,
})
task.delay(30, function()
	if received == 0 then
		player:SetAttribute("Todo11GadgetResult", "TIMEOUT")
	end
end)
