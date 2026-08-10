--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local rawArgs: unknown = StudioTestService:GetTestArgs()

local function exactTodo13RoundFailure(args: string): boolean
	local parts = string.split(args, ":")
	local placeBytes = tonumber(parts[9])
	if
		#parts ~= 10
		or parts[1] ~= "todo13"
		or parts[2] ~= "round"
		or parts[3] ~= "failure"
		or (parts[5] ~= "" and parts[5] ~= "studio-forged-intents-and-transition-drop-recover")
		or #parts[6] ~= 40
		or string.find(parts[6], "[^0-9a-f]") ~= nil
		or #parts[7] ~= 40
		or string.find(parts[7], "[^0-9a-f]") ~= nil
		or #parts[8] ~= 64
		or string.find(parts[8], "[^0-9a-f]") ~= nil
		or placeBytes == nil
		or placeBytes % 1 ~= 0
		or placeBytes <= 0
		or parts[10] ~= table.concat({ parts[6], parts[7], parts[8], parts[9] }, ".")
	then
		return false
	end
	local bindingModule = ReplicatedStorage:FindFirstChild("BootstrapBuildBinding")
	if bindingModule == nil or not bindingModule:IsA("ModuleScript") then
		return false
	end
	local bindingOk, bindingValue = pcall(require, bindingModule)
	return bindingOk
		and type(bindingValue) == "table"
		and bindingValue.schemaVersion == 2
		and bindingValue.projectName == "FoodChain"
		and bindingValue.sourcesClean == true
		and bindingValue.commitSha == parts[6]
		and bindingValue.treeSha == parts[7]
end

local todo7Failure = type(rawArgs) == "string"
	and string.find(rawArgs, "todo7:round:failure:", 1, true) ~= nil
	and string.find(rawArgs, "studio-forged-intents-and-transition-drop-recover", 1, true)
		~= nil
if type(rawArgs) ~= "string" or (not todo7Failure and not exactTodo13RoundFailure(rawArgs)) then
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
