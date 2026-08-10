--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local args = StudioTestService:GetTestArgs()
if type(args) ~= "string" or string.sub(args, 1, 7) ~= "todo11:" then
	return
end

local player = Players.LocalPlayer
local resultRemote = ReplicatedStorage:WaitForChild("FoodChainGadgetResult") :: RemoteEvent
local requestRemote = ReplicatedStorage:WaitForChild("FoodChainGadgetRequest") :: RemoteEvent
local received = false
resultRemote.OnClientEvent:Connect(function(result)
	if type(result) == "table" then
		received = true
		player:SetAttribute("Todo11GadgetResult", if result.ok then "OK" else result.reason)
	end
end)
player:SetAttribute("Todo11GadgetReady", true)
requestRemote:FireServer({
	gadgetId = "VineSnare",
	economySeq = 1,
	placementSafe = true,
	destinationSafe = true,
})
task.delay(20, function()
	if not received then
		player:SetAttribute("Todo11GadgetResult", "TIMEOUT")
	end
end)
