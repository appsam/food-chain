--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

-- Vine Snare arms after 60 server ticks. Keep the replacement request beyond
-- that boundary so the real happy case observes its trigger before the shared
-- placed-object slot is reused by Push Plate.
local HAPPY_SECOND_INTENT_DELAY_SECONDS = 1.25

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
local readyRemote = ReplicatedStorage:WaitForChild("FoodChainGadgetClientReady") :: RemoteEvent
local startRemote = ReplicatedStorage:WaitForChild("FoodChainGadgetStart") :: RemoteEvent
while #Players:GetPlayers() < 6 or player.Character == nil do
	task.wait(0.1)
end
local ordered = Players:GetPlayers()
table.sort(ordered, function(left, right)
	return left.UserId < right.UserId
end)
local playerIndex = table.find(ordered, player) or 0
local received = 0
local sent = 0
local terminal = false
local started = false

local function sendNext()
	if terminal then
		return
	end
	sent += 1
	requestRemote:FireServer({
		economySeq = sent,
		intent = "activate",
		studioMode = mode,
		-- Forged authority hints must be ignored by the production decoder.
		targetUserId = -999999,
		selectedItemId = "forged-item",
		placementSafe = true,
		destinationSafe = true,
		pushDistance = 999,
	})
end

resultRemote.OnClientEvent:Connect(function(result)
	if type(result) == "table" then
		received += 1
		terminal = result.terminal == true
		player:SetAttribute("Todo11GadgetResult", if terminal then "OK" else "RUNNING")
		if not terminal then
			if mode == "happy" and playerIndex == 1 and sent < 2 then
				task.delay(HAPPY_SECOND_INTENT_DELAY_SECONDS, sendNext)
			end
		end
	end
end)
startRemote.OnClientEvent:Connect(function()
	started = true
end)
player:SetAttribute("Todo11GadgetReady", true)
readyRemote:FireServer()
while not started do
	task.wait()
end
if mode == "failure" then
	for attempt = 1, 3 do
		task.delay(playerIndex * 0.08 + (attempt - 1) * 0.7, sendNext)
	end
else
	task.delay(playerIndex * 0.08, sendNext)
end
task.delay(30, function()
	if received == 0 then
		player:SetAttribute("Todo11GadgetResult", "TIMEOUT")
	end
end)
