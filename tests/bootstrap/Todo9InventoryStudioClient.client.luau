--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local rawArgs: unknown = StudioTestService:GetTestArgs()
if type(rawArgs) ~= "string" or string.sub(rawArgs, 1, 16) ~= "todo9:inventory:" then
	return
end

local player = Players.LocalPlayer
local commandInstance = ReplicatedStorage:WaitForChild("FoodChainTodo9InventoryClientCommand", 60)
local intentInstance = ReplicatedStorage:WaitForChild("FoodChainTodo9InventoryIntent", 60)
if
	commandInstance == nil
	or not commandInstance:IsA("RemoteEvent")
	or intentInstance == nil
	or not intentInstance:IsA("RemoteEvent")
then
	error("TODO9_CLIENT_REMOTE_MISSING")
end
local commandRemote = commandInstance
local intentRemote = intentInstance

commandRemote.OnClientEvent:Connect(
	function(
		operation: unknown,
		traceId: unknown,
		pickupId: unknown,
		pickupVersion: unknown,
		pickupGeneration: unknown,
		ingredientId: unknown,
		position: unknown
	)
		if
			type(operation) ~= "string"
			or type(traceId) ~= "string"
			or type(pickupId) ~= "string"
			or type(pickupVersion) ~= "number"
			or type(pickupGeneration) ~= "number"
			or type(ingredientId) ~= "string"
			or typeof(position) ~= "Vector3"
		then
			return
		end
		local character = player.Character or player.CharacterAdded:Wait()
		character:PivotTo(CFrame.new(position))
		task.wait(0.1)
		intentRemote:FireServer(
			operation,
			traceId,
			pickupId,
			pickupVersion,
			pickupGeneration,
			ingredientId
		)
		commandRemote:FireServer("sent", traceId, player.UserId)
	end
)
