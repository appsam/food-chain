--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local rawArgs: unknown = StudioTestService:GetTestArgs()
if type(rawArgs) ~= "string" or not string.find(rawArgs, "todo7:spawn:", 1, true) then
	return
end

local readyInstance = ReplicatedStorage:WaitForChild("FoodChainTodo8ClientReady", 45)
if readyInstance == nil or not readyInstance:IsA("RemoteEvent") then
	error("TODO8_CLIENT_READY_REMOTE_MISSING")
end

readyInstance:FireServer()
