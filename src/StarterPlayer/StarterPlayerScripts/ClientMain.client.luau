--!strict

local LocalizationService = game:GetService("LocalizationService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local appFolder = playerGui:WaitForChild("App")
local AppController = require(appFolder:WaitForChild("AppController"))
local Layout = require(appFolder:WaitForChild("Layout"))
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

local function currentPhase(): string
	local phase = ReplicatedStorage:GetAttribute("FoodChainPhase")
	return if phase == "Phase1" or phase == "Phase2" then phase else "Lobby"
end

local function previewForReplicatedPhase()
	local phase = currentPhase()
	if phase == "Phase1" then
		return PreviewState.phaseOne()
	elseif phase == "Phase2" then
		return PreviewState.phaseTwo(false)
	end
	return PreviewState.waiting()
end

local preview = previewForReplicatedPhase()

local function safeInsetsFor(viewport: Vector2)
	local topLeft, bottomRight = GuiService:GetGuiInset()
	return Layout.runtimeInsets(viewport, topLeft, bottomRight)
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

local inputRemote: RemoteEvent? = nil
local function viewportChanged()
	mountForViewport()
	if inputRemote ~= nil then
		InputController.start(inputRemote, currentPhase())
		InputController.transition(currentPhase())
	end
end

local viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(viewportChanged)
local cameraConnection = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	local nextCamera = workspace.CurrentCamera
	if nextCamera == nil then
		return
	end
	viewportConnection:Disconnect()
	viewportConnection =
		nextCamera:GetPropertyChangedSignal("ViewportSize"):Connect(viewportChanged)
	viewportChanged()
end)
local insetConnection = GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(viewportChanged)

mountForViewport()
task.delay(1, viewportChanged)
task.delay(3, viewportChanged)
PresentationController.start()
local remoteInstance = ReplicatedStorage:WaitForChild("FoodChainInputIntent", 30)
if remoteInstance == nil or not remoteInstance:IsA("RemoteEvent") then
	error("INPUT_REMOTE_MISSING")
end
inputRemote = remoteInstance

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
local phaseConnection = ReplicatedStorage:GetAttributeChangedSignal("FoodChainPhase")
	:Connect(function()
		preview = previewForReplicatedPhase()
		mountForViewport()
		InputController.transition(currentPhase())
	end)
local characterConnection = player.CharacterAdded:Connect(function()
	InputController.resetCharacter()
	InputController.transition(currentPhase())
end)
script.Destroying:Once(function()
	viewportConnection:Disconnect()
	cameraConnection:Disconnect()
	insetConnection:Disconnect()
	phaseConnection:Disconnect()
	characterConnection:Disconnect()
	InputController.stop()
	CraftingController.stop()
	PresentationController.stop()
	AppController.unmount()
end)
