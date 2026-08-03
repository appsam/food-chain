--!strict

local LocalizationService = game:GetService("LocalizationService")
local Players = game:GetService("Players")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local appFolder = playerGui:WaitForChild("App")
local AppController = require(appFolder:WaitForChild("AppController"))
local PreviewState = require(appFolder:WaitForChild("PreviewState"))

local camera = workspace.CurrentCamera
while camera == nil do
	workspace:GetPropertyChangedSignal("CurrentCamera"):Wait()
	camera = workspace.CurrentCamera
end

local localeId = string.lower(LocalizationService.RobloxLocaleId)
local locale = if string.sub(localeId, 1, 2) == "ko" then "ko" else "en"
local preview = PreviewState.phaseTwo(false)

local function mountForViewport()
	local activeCamera = workspace.CurrentCamera
	local viewport = if activeCamera ~= nil
		then activeCamera.ViewportSize
		else Vector2.new(1366, 768)
	AppController.mount({
		parent = playerGui,
		locale = locale,
		viewport = viewport,
		safeInsets = { left = 0, top = 0, right = 0, bottom = 0 },
		preview = preview,
	})
end

mountForViewport()
local viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(mountForViewport)
script.Destroying:Once(function()
	viewportConnection:Disconnect()
	AppController.unmount()
end)
