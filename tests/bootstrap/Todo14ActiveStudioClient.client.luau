--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local args: unknown = StudioTestService:GetTestArgs()
if type(args) ~= "string" or string.sub(args, 1, 7) ~= "todo14:" then
	return
end

local player = Players.LocalPlayer
local input = ReplicatedStorage:WaitForChild("FoodChainInputIntent") :: RemoteEvent
local sequence = 14000

local function submit()
	local nonce = player:GetAttribute("Todo14ActiveIngressNonce")
	if type(nonce) ~= "string" or nonce == "" then
		return
	end
	sequence += 1
	local clientTick = math.floor(workspace:GetServerTimeNow() * 60)
	input:FireServer("Active1", "Begin", sequence, clientTick, 0, "Phase2")
	player:SetAttribute("Todo14ActiveIngressClientAck", nonce)
end

player:GetAttributeChangedSignal("Todo14ActiveIngressNonce"):Connect(submit)
submit()
