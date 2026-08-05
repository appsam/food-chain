--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local rawArgs: unknown = StudioTestService:GetTestArgs()
if
	type(rawArgs) ~= "string"
	or not string.find(rawArgs, "todo7:round:failure:", 1, true)
	or not string.find(rawArgs, "studio-forged-intents-and-transition-drop-recover", 1, true)
then
	return
end

local deadline = os.clock() + 10
while ReplicatedStorage:GetAttribute("FoodChainTodo7FailureReady") ~= true do
	if os.clock() >= deadline then
		error("TODO7_FAILURE_CLIENT_READY_TIMEOUT")
	end
	task.wait()
end

local remoteInstance = ReplicatedStorage:WaitForChild("FoodChainRoundIntent", 10)
if remoteInstance == nil or not remoteInstance:IsA("RemoteEvent") then
	error("TODO7_ROUND_INTENT_REMOTE_MISSING")
end

remoteInstance:FireServer("phaseAdvance", 1, "Phase2", 0)
remoteInstance:FireServer("rematch", 2)
