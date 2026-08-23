--!strict

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Presentation.PresentationConfig)

type QualityName = "DesktopHigh" | "MobileLow"
type FeedbackName = "HitFeedback" | "ScoreFeedback" | "CraftFeedback" | "PickupFeedback"
type CueName = "Pickup" | "CraftComplete" | "TrapArmed" | "HitConfirmed" | "ScoreAwarded"
type PhaseFamily = "Lobby" | "Phase1" | "Phase2" | "Results"
type Connection = RBXScriptConnection

local PresentationController = {}
local phaseConnection: Connection? = nil
local quality: QualityName = "DesktopHigh"
local generation = 0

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
	local lighting = Config.Lighting[phaseFamily(value)]
	Lighting.Brightness = lighting.brightness
	Lighting.ClockTime = lighting.clockTime
	Lighting.Ambient = lighting.ambient
	Lighting.OutdoorAmbient = lighting.outdoor
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = Config.LightingEnvironment.diffuseScale
	Lighting.EnvironmentSpecularScale = Config.LightingEnvironment.specularScale
end

function PresentationController.setQuality(nextQuality: QualityName)
	quality = nextQuality
end

function PresentationController.qualityContract()
	return Config.Quality[quality]
end

function PresentationController.playSpatialFeedback(cueName: CueName, origin: BasePart): boolean
	local cue = Config.Audio[cueName]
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
	highlight.Parent = target
	task.delay(feedback.duration, function()
		if ownGeneration <= generation and highlight.Parent ~= nil then
			highlight:Destroy()
		end
	end)
end

function PresentationController.cancelFeedback()
	generation += 1
end

function PresentationController.start()
	if phaseConnection ~= nil then
		return
	end
	local function refresh()
		local phase = ReplicatedStorage:GetAttribute("FoodChainPhase")
		applyPhase(if type(phase) == "string" then phase else "Lobby")
	end
	refresh()
	phaseConnection = ReplicatedStorage:GetAttributeChangedSignal("FoodChainPhase"):Connect(refresh)
end

function PresentationController.stop()
	generation += 1
	if phaseConnection ~= nil then
		phaseConnection:Disconnect()
		phaseConnection = nil
	end
end

return table.freeze(PresentationController)
