--!strict

local CollectionService = game:GetService("CollectionService")
local HapticService = game:GetService("HapticService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Presentation.PresentationConfig)

type QualityName = "DesktopHigh" | "MobileLow"
type FeedbackName = "HitFeedback" | "ScoreFeedback" | "CraftFeedback" | "PickupFeedback"
type CueName = "Pickup" | "CraftComplete" | "TrapArmed" | "HitConfirmed" | "ScoreAwarded"
type AudioDiagnostic = "UNKNOWN_AUDIO_CUE"
type PhaseFamily = "Lobby" | "Phase1" | "Phase2" | "Results"
local PresentationController = {}
local quality: QualityName = "DesktopHigh"
local reducedMotion = false
local colorAssist = false
local generation = 0
local connections: { RBXScriptConnection } = {}
local decorations: { Instance } = {}
local highlights: { Highlight } = {}
local lastPhase: PhaseFamily = "Lobby"
local lastPickupCount = 0
local shrinkParts: { Part } = {}
local shrinkUpdateElapsed = 0

-- PresentationOnly: these effects are cosmetic witnesses and are never authoritative for hits,
-- scores, crafting, traps, phase timing, or any other gameplay outcome.
local function phaseFamily(value: string): PhaseFamily
	if string.sub(value, 1, 6) == "Phase1" or string.sub(value, 1, 2) == "P1" then
		return "Phase1"
	elseif value == "Phase2" or value == "PHASE_2" then
		return "Phase2"
	elseif value == "Results" or value == "RESULTS" then
		return "Results"
	end
	return "Lobby"
end

local function applyPhase(value: string)
	local family = phaseFamily(value)
	local lighting = Config.Lighting[family]
	Lighting.Brightness = lighting.brightness
	Lighting.ClockTime = lighting.clockTime
	Lighting.Ambient = lighting.ambient
	Lighting.OutdoorAmbient = lighting.outdoor
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = Config.LightingEnvironment.diffuseScale
	Lighting.EnvironmentSpecularScale = Config.LightingEnvironment.specularScale
	for _, instance in ipairs(CollectionService:GetTagged("ArenaBoundary")) do
		if instance:IsA("BasePart") then
			instance.Transparency = if family == "Phase2"
				then Config.Feedback.boundaryActiveTransparency
				else Config.Feedback.boundaryInactiveTransparency
		end
	end
	lastPhase = family
end

local function updateShrinkBoundary()
	local visible = lastPhase == "Phase2"
	local radius = Config.ArenaTelegraph.startRadius
	if visible then
		local deadline = ReplicatedStorage:GetAttribute("FoodChainRoundDeadline")
		if type(deadline) == "number" then
			local remaining = math.max(0, deadline - Workspace:GetServerTimeNow())
			local elapsed = Config.ArenaTelegraph.phaseDuration - remaining
			local progress = math.clamp(
				(elapsed - Config.ArenaTelegraph.shrinkStart)
					/ (Config.ArenaTelegraph.shrinkEnd - Config.ArenaTelegraph.shrinkStart),
				0,
				1
			)
			radius = Config.ArenaTelegraph.startRadius
				+ (Config.ArenaTelegraph.endRadius - Config.ArenaTelegraph.startRadius)
					* progress
		end
	end
	for index, part in ipairs(shrinkParts) do
		local angle = math.rad((index - 1) * 360 / Config.ArenaTelegraph.segmentCount)
		local vector = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local position = Config.ArenaTelegraph.center + vector * radius
		part.CFrame = CFrame.lookAt(position, Config.ArenaTelegraph.center)
		part.Transparency = if visible
			then Config.ArenaTelegraph.activeTransparency
			else Config.Feedback.detailHiddenTransparency
		local label = part:FindFirstChild("ArenaShrinkLabel")
		if label ~= nil and label:IsA("BillboardGui") then
			label.Enabled = visible
		end
	end
end

local function addShrinkLabel(part: Part)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "ArenaShrinkLabel"
	billboard.Size = Config.Geometry.labelSize
	billboard.StudsOffset = Config.Geometry.labelStudsOffset
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = Config.Geometry.labelMaxDistance
	billboard.Enabled = false
	billboard:SetAttribute("PresentationOnly", true)
	billboard:SetAttribute("ShapeVersion", "v1")
	billboard:SetAttribute("TimingScale", Config.Telegraphs.ArenaBoundary.timingScale)
	billboard.Parent = part

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Config.Palette.nearBlack
	label.BackgroundTransparency = Config.Feedback.labelBackgroundTransparency
	label.BorderSizePixel = 0
	label.Font = Enum.Font.GothamBold
	label.TextSize = Config.Geometry.labelTextSize
	label.TextColor3 = Config.Telegraphs.ArenaBoundary.color
	label.TextStrokeColor3 = Config.Palette.nearBlack
	label.TextStrokeTransparency = Config.Feedback.labelStrokeTransparency
	label.Text = Config.Telegraphs.ArenaBoundary.WarningLabel
	label.Parent = billboard

	local outline = Instance.new("UIStroke")
	outline.Color = Config.Telegraphs.ArenaBoundary.color
	outline.Thickness = 2
	outline.Transparency = 0.1
	outline.Parent = label
	table.insert(decorations, billboard)
end

local function createShrinkBoundary()
	for index = 1, Config.ArenaTelegraph.segmentCount do
		local part = Instance.new("Part")
		part.Name = `ArenaShrink{string.format("%02d", index)}`
		part.Size = Config.ArenaTelegraph.segmentSize
		part.Color = Config.Telegraphs.ArenaBoundary.color
		part.Material = Enum.Material.Neon
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part:SetAttribute("PresentationOnly", true)
		part:SetAttribute("ShapeVersion", "v1")
		part:SetAttribute("TimingScale", Config.Telegraphs.ArenaBoundary.timingScale)
		part.Parent = Workspace
		if (index - 1) % 12 == 0 then
			addShrinkLabel(part)
		end
		table.insert(shrinkParts, part)
		table.insert(decorations, part)
	end
	updateShrinkBoundary()
end

local function applyQuality()
	local contract = Config.Quality[quality]
	for _, instance in ipairs(CollectionService:GetTagged("PresentationPrimitive")) do
		if instance:IsA("BasePart") then
			local detailLevel = instance:GetAttribute("DetailLevel")
			local level = if type(detailLevel) == "number" then detailLevel else 1
			local base = instance:GetAttribute("BaseTransparency")
			instance.Transparency = if level > contract.decorativeDensity
				then Config.Feedback.detailHiddenTransparency
				else if type(base) == "number" then base else 0
		end
	end
end

local function applyAccessibility()
	local world = workspace:FindFirstChild("FoodChainWorld")
	if world == nil then
		return
	end
	for _, instance in ipairs(world:GetDescendants()) do
		if instance:IsA("BillboardGui") and instance:GetAttribute("ColorAssistOnly") == true then
			instance.Enabled = colorAssist
		end
	end
	for _, instance in ipairs(decorations) do
		if instance:IsA("BillboardGui") and instance:GetAttribute("ColorAssistOnly") == true then
			instance.Enabled = colorAssist
		end
	end
end

function PresentationController.setQuality(nextQuality: QualityName)
	quality = nextQuality
	applyQuality()
end

function PresentationController.qualityContract()
	return Config.Quality[quality]
end

function PresentationController.setViewport(viewport: Vector2)
	PresentationController.setQuality(
		if viewport.X <= Config.Quality.mobileMaximumWidth then "MobileLow" else "DesktopHigh"
	)
end

function PresentationController.setAccessibility(
	nextColorAssist: boolean,
	nextReducedMotion: boolean
)
	colorAssist = nextColorAssist
	reducedMotion = nextReducedMotion
	applyAccessibility()
end

local function pulseHaptic()
	local supported = false
	pcall(function()
		supported =
			HapticService:IsMotorSupported(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Small)
	end)
	if not supported then
		return
	end
	pcall(function()
		HapticService:SetMotor(
			Enum.UserInputType.Gamepad1,
			Enum.VibrationMotor.Small,
			Config.Haptics.strength
		)
	end)
	task.delay(Config.Haptics.duration, function()
		pcall(function()
			HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Small, 0)
		end)
	end)
end

function PresentationController.playSpatialFeedback(
	cueName: CueName,
	origin: BasePart
): (boolean, AudioDiagnostic?)
	local cue = if type(cueName) == "string" then Config.Audio[cueName] else nil
	if cue == nil then
		warn(`PresentationController:UNKNOWN_AUDIO_CUE:{tostring(cueName)}`)
		return false, "UNKNOWN_AUDIO_CUE"
	end
	if cue.playback == "local-safe-haptic" then
		pulseHaptic()
		return false
	end
	if cue.assetId == "" then
		return false
	end
	local sound = Instance.new("Sound")
	sound.Name = `{cueName}PresentationOnly`
	sound.SoundId = cue.assetId
	sound.Volume = cue.volume
	sound.RollOffMinDistance = cue.rollOffMin
	sound.RollOffMaxDistance = cue.rollOffMax
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound:SetAttribute("PresentationOnly", true)
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	sound.Parent = origin
	sound:Play()
	return true
end

function PresentationController.showFeedback(feedbackName: FeedbackName, target: Instance)
	local feedback = Config.Telegraphs[feedbackName]
	local transitionSeconds = if reducedMotion
		then Config.Quality.ReducedMotion.transitionSeconds
		else feedback.duration
	if transitionSeconds <= 0 then
		return
	end
	generation += 1
	local ownGeneration = generation
	local highlight = Instance.new("Highlight")
	highlight.Name = `{feedbackName}PresentationOnly`
	highlight.Adornee = target
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.FillTransparency = Config.Feedback.fillTransparency
	highlight.OutlineTransparency = Config.Feedback.outlineTransparency
	highlight.OutlineColor = feedback.color
	highlight:SetAttribute("PresentationOnly", true)
	highlight:SetAttribute("ReducedMotion", reducedMotion)
	highlight.Parent = target
	table.insert(highlights, highlight)
	task.delay(transitionSeconds, function()
		if ownGeneration <= generation and highlight.Parent ~= nil then
			highlight:Destroy()
		end
	end)
end

function PresentationController.cancelFeedback()
	generation += 1
	for _, highlight in ipairs(highlights) do
		highlight:Destroy()
	end
	table.clear(highlights)
end

local function feedbackTarget(): (Model?, BasePart?)
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return character, if root and root:IsA("BasePart") then root else nil
end

local function emitFeedback(feedbackName: FeedbackName, cueName: CueName)
	local target, origin = feedbackTarget()
	if target ~= nil then
		PresentationController.showFeedback(feedbackName, target)
	end
	if origin ~= nil then
		PresentationController.playSpatialFeedback(cueName, origin)
	end
end

local function fieldIsTrue(raw: unknown, field: string): boolean
	return type(raw) == "table" and raw[field] == true
end

local function connectRemote(name: string, callback: (unknown) -> ())
	local instance = ReplicatedStorage:FindFirstChild(name)
	if instance ~= nil and instance:IsA("RemoteEvent") then
		table.insert(connections, instance.OnClientEvent:Connect(callback))
	end
end

local function attachGadgetTelegraph(instance: Instance)
	if not instance:IsA("BasePart") or instance:FindFirstChild("PresentationTelegraph") ~= nil then
		return
	end
	local selection = Instance.new("SelectionBox")
	selection.Name = "PresentationTelegraph"
	selection.Adornee = instance
	selection.Color3 = Config.Telegraphs.TrapWarning.color
	selection.SurfaceTransparency = Config.Feedback.telegraphSurfaceTransparency
	selection.LineThickness = Config.Feedback.telegraphLineThickness
	selection:SetAttribute("PresentationOnly", true)
	selection:SetAttribute("ShapeVersion", "v1")
	selection:SetAttribute("TimingScale", Config.Telegraphs.TrapWarning.timingScale)
	selection.Parent = instance
	table.insert(decorations, selection)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "AssistLabel"
	billboard.Size = Config.Geometry.labelSize
	billboard.StudsOffset = Config.Geometry.labelStudsOffset
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = Config.Geometry.labelMaxDistance
	billboard.Enabled = true
	billboard:SetAttribute("PresentationOnly", true)
	billboard:SetAttribute("ColorAssistOnly", false)
	billboard:SetAttribute("ShapeVersion", "v1")
	billboard:SetAttribute("TimingScale", Config.Telegraphs.TrapWarning.timingScale)
	billboard.Parent = instance
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Config.Palette.nearBlack
	label.BackgroundTransparency = Config.Feedback.labelBackgroundTransparency
	label.BorderSizePixel = 0
	label.Font = Enum.Font.GothamBold
	label.TextSize = Config.Geometry.labelTextSize
	label.TextColor3 = Config.Telegraphs.TrapWarning.color
	label.TextStrokeColor3 = Config.Palette.nearBlack
	label.TextStrokeTransparency = Config.Feedback.labelStrokeTransparency
	label.Text = Config.Telegraphs.TrapWarning.WarningLabel
	label.Parent = billboard
	local outline = Instance.new("UIStroke")
	outline.Color = Config.Telegraphs.TrapWarning.color
	outline.Thickness = 2
	outline.Transparency = 0.1
	outline.Parent = label
	table.insert(decorations, billboard)
end

local function bindSettingsRoot(instance: Instance)
	if not instance:IsA("ScreenGui") or instance.Name ~= "FoodChainApp" then
		return
	end
	local function refresh()
		PresentationController.setAccessibility(
			instance:GetAttribute("ColorAssist") == true,
			instance:GetAttribute("ReducedMotion") == true
		)
	end
	refresh()
	table.insert(connections, instance:GetAttributeChangedSignal("ColorAssist"):Connect(refresh))
	table.insert(connections, instance:GetAttributeChangedSignal("ReducedMotion"):Connect(refresh))
end

function PresentationController.start()
	if #connections > 0 then
		return
	end
	local function refresh()
		local phase = ReplicatedStorage:GetAttribute("FoodChainPhase")
		local nextPhase = if type(phase) == "string" then phaseFamily(phase) else "Lobby"
		local previousPhase = lastPhase
		applyPhase(if type(phase) == "string" then phase else "Lobby")
		if nextPhase == "Results" and previousPhase ~= "Results" then
			emitFeedback("ScoreFeedback", "ScoreAwarded")
		end
	end
	refresh()
	table.insert(
		connections,
		ReplicatedStorage:GetAttributeChangedSignal("FoodChainPhase"):Connect(refresh)
	)
	connectRemote("FoodChainCraftResult", function(raw)
		if fieldIsTrue(raw, "ok") then
			emitFeedback("CraftFeedback", "CraftComplete")
		end
	end)
	connectRemote("FoodChainCombatResult", function(raw)
		if fieldIsTrue(raw, "ok") and fieldIsTrue(raw, "actionAccepted") then
			emitFeedback("HitFeedback", "HitConfirmed")
		end
	end)
	connectRemote("FoodChainGadgetResult", function(raw)
		if fieldIsTrue(raw, "ok") then
			emitFeedback("PickupFeedback", "TrapArmed")
		end
	end)
	local initialPickupCount = ReplicatedStorage:GetAttribute("FoodChainClaimReceiptCount")
	lastPickupCount = if type(initialPickupCount) == "number" then initialPickupCount else 0
	table.insert(
		connections,
		ReplicatedStorage:GetAttributeChangedSignal("FoodChainClaimReceiptCount"):Connect(function()
			local nextCount = ReplicatedStorage:GetAttribute("FoodChainClaimReceiptCount")
			if type(nextCount) == "number" and nextCount > lastPickupCount then
				emitFeedback("PickupFeedback", "Pickup")
				lastPickupCount = nextCount
			end
		end)
	)
	for _, instance in ipairs(CollectionService:GetTagged("ServerOwnedGadget")) do
		attachGadgetTelegraph(instance)
	end
	table.insert(
		connections,
		CollectionService:GetInstanceAddedSignal("ServerOwnedGadget"):Connect(attachGadgetTelegraph)
	)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	for _, instance in ipairs(playerGui:GetChildren()) do
		bindSettingsRoot(instance)
	end
	table.insert(connections, playerGui.ChildAdded:Connect(bindSettingsRoot))
	createShrinkBoundary()
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(deltaTime)
			shrinkUpdateElapsed += deltaTime
			if shrinkUpdateElapsed >= Config.ArenaTelegraph.updateInterval then
				shrinkUpdateElapsed = 0
				updateShrinkBoundary()
			end
		end)
	)
	applyQuality()
	applyAccessibility()
end

function PresentationController.stop()
	PresentationController.cancelFeedback()
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
	for _, decoration in ipairs(decorations) do
		decoration:Destroy()
	end
	table.clear(decorations)
	table.clear(shrinkParts)
	shrinkUpdateElapsed = 0
end

return table.freeze(PresentationController)
