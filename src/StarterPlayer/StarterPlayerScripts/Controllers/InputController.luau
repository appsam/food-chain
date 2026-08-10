--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local ActionMap = require(ReplicatedStorage.Shared.Input.ActionMap)
local RoundConfig = require(ReplicatedStorage.Shared.Config.Round)
local CameraController = require(script.Parent.CameraController)
local InputInterpreter = require(ReplicatedStorage.Shared.Input.InputInterpreter)
local JumpPolicy = require(ReplicatedStorage.Shared.Input.JumpPolicy)
local InputIntentContract = require(ReplicatedStorage.Shared.Net.InputIntentContract)

type Emission = InputIntentContract.Intent
type Command = ActionMap.Command
type Interpreter = {
	handle: (string, string, string, string, number, number, string?) -> boolean,
	transition: (string, number, number) -> (),
	cancelAll: (number, number) -> (),
	jump: (string, number, number) -> boolean,
	resetCharacter: () -> (),
}

local player = Players.LocalPlayer
local connections: { RBXScriptConnection } = {}
local interpreter: Interpreter? = nil
local activeRemote: RemoteEvent? = nil
local activePhase = "Lobby"

local TOUCH_CONTROLS: { [string]: string } = table.freeze({
	["hud.control.attack"] = "hud.control.attack",
	["hud.control.dash"] = "hud.control.dash",
	["hud.control.activeOne"] = "hud.control.activeOne",
	["hud.control.activeTwo"] = "hud.control.activeTwo",
	["hud.control.interact"] = "hud.control.interact",
	["hud.control.context"] = "hud.control.context",
	["hud.control.compass"] = "hud.control.compass",
	["hud.control.inventory"] = "hud.control.inventory",
})

local function resolveTouchControl(guiName: string, phase: string): Command?
	local physical = TOUCH_CONTROLS[guiName]
	if physical == nil then
		return nil
	end
	return ActionMap.resolve("Touch", physical, phase)
end

local function cameraYaw(): number
	local camera = workspace.CurrentCamera
	return if camera == nil then 0 else CameraController.yawFromCamera(camera)
end

local function clientTick(): number
	return math.floor(workspace:GetServerTimeNow() * RoundConfig.TicksPerSecond)
end

local function physicalFor(input: InputObject): (string?, string?)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		return "Desktop", "MouseButton1"
	end
	if string.sub(input.UserInputType.Name, 1, 7) == "Gamepad" then
		return "Gamepad", input.KeyCode.Name
	end
	if input.UserInputType == Enum.UserInputType.Keyboard then
		return "Desktop", input.KeyCode.Name
	end
	return nil, nil
end

local function handleInput(input: InputObject, state: string)
	local current = interpreter
	if current == nil then
		return
	end
	local device, physical = physicalFor(input)
	if device ~= nil and physical ~= nil then
		current.handle(device, physical, state, activePhase, clientTick(), cameraYaw(), nil)
	end
end

local function bindTouchControls(playerGui: PlayerGui)
	for guiName, physical in pairs(TOUCH_CONTROLS) do
		local candidate = playerGui:FindFirstChild(guiName, true)
		if candidate ~= nil and candidate:IsA("GuiObject") then
			table.insert(
				connections,
				candidate.InputBegan:Connect(function(input: InputObject)
					local current = interpreter
					local command = resolveTouchControl(guiName, activePhase)
					if
						current ~= nil
						and command ~= nil
						and input.UserInputType == Enum.UserInputType.Touch
					then
						current.handle(
							"Touch",
							physical,
							"Begin",
							activePhase,
							clientTick(),
							cameraYaw(),
							tostring(input)
						)
					end
				end)
			)
			table.insert(
				connections,
				candidate.InputEnded:Connect(function(input: InputObject)
					local current = interpreter
					local command = resolveTouchControl(guiName, activePhase)
					if
						current ~= nil
						and command ~= nil
						and input.UserInputType == Enum.UserInputType.Touch
					then
						current.handle(
							"Touch",
							physical,
							"End",
							activePhase,
							clientTick(),
							cameraYaw(),
							tostring(input)
						)
					end
				end)
			)
		end
	end
end

local function stop()
	local current = interpreter
	if current ~= nil then
		current.cancelAll(clientTick(), cameraYaw())
	end
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
	interpreter = nil
	activeRemote = nil
	CameraController.stop()
end

local function start(remote: RemoteEvent, phase: string)
	stop()
	activeRemote = remote
	activePhase = phase
	interpreter = InputInterpreter.new(function(intent: Emission)
		local destination = activeRemote
		if destination ~= nil then
			destination:FireServer(
				intent.command,
				intent.state,
				intent.sequence,
				intent.clientTick,
				intent.cameraYaw,
				intent.phase
			)
		end
	end)

	local camera = workspace.CurrentCamera
	if camera ~= nil then
		CameraController.start(player, camera)
	end
	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input, processed)
			if not processed then
				handleInput(input, "Begin")
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputEnded:Connect(function(input)
			handleInput(input, "End")
		end)
	)
	table.insert(
		connections,
		UserInputService.JumpRequest:Connect(function()
			local current = interpreter
			if current ~= nil and JumpPolicy.allowsVoluntary(activePhase) then
				current.jump(activePhase, clientTick(), cameraYaw())
			end
		end)
	)
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui ~= nil then
		bindTouchControls(playerGui)
	end
end

local function transition(phase: string)
	local current = interpreter
	if current ~= nil and phase ~= activePhase then
		current.transition(phase, clientTick(), cameraYaw())
	end
	activePhase = phase
	local character = player.Character
	local humanoid = if character == nil then nil else character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		local playerGui = player:FindFirstChildOfClass("PlayerGui")
		local candidate = if playerGui == nil
			then nil
			else playerGui:FindFirstChild("JumpButton", true)
		local jumpButton = if candidate ~= nil and candidate:IsA("GuiObject")
			then candidate
			else nil
		JumpPolicy.apply(phase, humanoid, jumpButton)
	end
end

local function resetCharacter()
	local current = interpreter
	if current ~= nil then
		current.resetCharacter()
	end
end

return table.freeze({
	start = start,
	stop = stop,
	transition = transition,
	resetCharacter = resetCharacter,
	resolveTouchControl = resolveTouchControl,
})
