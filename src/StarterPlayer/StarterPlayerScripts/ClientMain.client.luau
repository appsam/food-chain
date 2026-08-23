--!strict

local LocalizationService = game:GetService("LocalizationService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local appFolder = playerGui:WaitForChild("App")
local AppController = require(appFolder:WaitForChild("AppController"))
local PreviewState = require(appFolder:WaitForChild("PreviewState"))
local InputController = require(script.Parent.Controllers.InputController)
local CraftingController = require(script.Parent.Controllers.CraftingController)
local PresentationController = require(script.Parent.Controllers.PresentationController)

local camera = workspace.CurrentCamera
while camera == nil do
	workspace:GetPropertyChangedSignal("CurrentCamera"):Wait()
	camera = workspace.CurrentCamera
end

local localeId = string.lower(LocalizationService.RobloxLocaleId)
local locale = if string.sub(localeId, 1, 2) == "ko" then "ko" else "en"
local preview = PreviewState.phaseTwo(false)

local function safeInsetsFor(
	viewport: Vector2
): { left: number, top: number, right: number, bottom: number }
	if viewport.X >= 1100 and viewport.Y >= 600 then
		return { left = 0, top = 0, right = 0, bottom = 0 }
	end
	local topLeft, bottomRight = GuiService:GetGuiInset()
	return {
		left = topLeft.X,
		top = topLeft.Y,
		right = bottomRight.X,
		bottom = bottomRight.Y,
	}
end

local function mountForViewport()
	local activeCamera = workspace.CurrentCamera
	local viewport = if activeCamera ~= nil
		then activeCamera.ViewportSize
		else Vector2.new(1366, 768)
	PresentationController.setViewport(viewport)
	AppController.mount({
		parent = playerGui,
		locale = locale,
		viewport = viewport,
		safeInsets = safeInsetsFor(viewport),
		preview = preview,
	})
end

mountForViewport()
PresentationController.start()
local remoteInstance = ReplicatedStorage:WaitForChild("FoodChainInputIntent", 30)
if remoteInstance == nil or not remoteInstance:IsA("RemoteEvent") then
	error("INPUT_REMOTE_MISSING")
end

local function currentPhase(): string
	local phase = ReplicatedStorage:GetAttribute("FoodChainPhase")
	return if phase == "Phase1" or phase == "Phase2" then phase else "Lobby"
end

InputController.start(remoteInstance, currentPhase())
local craftRemote = ReplicatedStorage:WaitForChild("FoodChainCraftRequest", 30)
local craftCancelRemote = ReplicatedStorage:WaitForChild("FoodChainCraftCancel", 30)
local craftChoiceRemote = ReplicatedStorage:WaitForChild("FoodChainCraftChoice", 30)
if
	craftRemote == nil
	or not craftRemote:IsA("RemoteEvent")
	or craftCancelRemote == nil
	or not craftCancelRemote:IsA("RemoteEvent")
	or craftChoiceRemote == nil
	or not craftChoiceRemote:IsA("RemoteEvent")
then
	error("CRAFT_REMOTE_MISSING")
end
CraftingController.start(craftRemote, craftCancelRemote, craftChoiceRemote)
InputController.transition(currentPhase())
local viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
	mountForViewport()
	InputController.start(remoteInstance, currentPhase())
	InputController.transition(currentPhase())
end)
local phaseConnection = ReplicatedStorage:GetAttributeChangedSignal("FoodChainPhase")
	:Connect(function()
		InputController.transition(currentPhase())
	end)
local characterConnection = player.CharacterAdded:Connect(function()
	InputController.resetCharacter()
	InputController.transition(currentPhase())
end)
script.Destroying:Once(function()
	viewportConnection:Disconnect()
	phaseConnection:Disconnect()
	characterConnection:Disconnect()
	InputController.stop()
	CraftingController.stop()
	PresentationController.stop()
	AppController.unmount()
end)
