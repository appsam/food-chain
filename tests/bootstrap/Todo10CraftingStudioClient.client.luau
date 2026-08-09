--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local args = StudioTestService:GetTestArgs()
if type(args) ~= "string" or string.sub(args, 1, 7) ~= "todo10:" then
	return
end

local command = ReplicatedStorage:WaitForChild("FoodChainTodo10CraftCommand", 60)
local request = ReplicatedStorage:WaitForChild("FoodChainCraftRequest", 60)
local result = ReplicatedStorage:WaitForChild("FoodChainCraftResult", 60)
local choice = ReplicatedStorage:WaitForChild("FoodChainCraftChoice", 60)
if
	command == nil
	or not command:IsA("RemoteEvent")
	or request == nil
	or not request:IsA("RemoteEvent")
	or result == nil
	or not result:IsA("RemoteEvent")
	or choice == nil
	or not choice:IsA("RemoteEvent")
then
	error("TODO10_CLIENT_BOUNDARY_MISSING")
end

result.OnClientEvent:Connect(function(payload)
	command:FireServer("result", payload)
end)
command.OnClientEvent:Connect(function(payload)
	if type(payload) == "table" and payload.kind == "choice" then
		choice:FireServer({ choice = payload.choice, sequence = payload.sequence })
	else
		request:FireServer(payload)
	end
	command:FireServer("sent")
end)
command:FireServer("ready")
