--!strict

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Presentation.PresentationConfig)

local function expect(value: boolean, code: string)
	if not value then
		error(code)
	end
end

local function root(): Instance
	local value = Workspace:FindFirstChild("FoodChainWorld")
	if value == nil then
		value = Workspace:WaitForChild("FoodChainWorld", 5)
	end
	if value == nil then
		error("PRESENTATION_WORLD_MISSING")
	end
	return value
end

local tests = {
	{
		name = "original-primitive-sector-identities-and-silhouettes-are-readable",
		class = "happy",
		run = function(_seed: number): unknown
			local world = root()
			local sectors = 0
			local silhouettes = 0
			local presentationParts = 0
			for _, descendant in ipairs(world:GetDescendants()) do
				if CollectionService:HasTag(descendant, "SectorIdentity") then
					sectors += 1
				end
				if CollectionService:HasTag(descendant, "GameplaySilhouette") then
					silhouettes += 1
				end
				if
					descendant:IsA("BasePart")
					and descendant:GetAttribute("PresentationOnly") == true
				then
					presentationParts += 1
					expect(not descendant.CanCollide, "PRESENTATION_COLLISION_FORBIDDEN")
					expect(not descendant.CanTouch, "PRESENTATION_TOUCH_FORBIDDEN")
					expect(not descendant.CanQuery, "PRESENTATION_QUERY_FORBIDDEN")
				end
			end
			expect(sectors == 4, "SECTOR_IDENTITY_COUNT_INVALID")
			expect(silhouettes == 3, "SILHOUETTE_COUNT_INVALID")
			expect(presentationParts >= 28, "PRESENTATION_PRIMITIVE_COUNT_INVALID")
			return {
				sectors = sectors,
				silhouettes = silhouettes,
				presentationParts = presentationParts,
			}
		end,
	},
	{
		name = "mandatory-telegraphs-survive-quality-accessibility-and-skin-modes",
		class = "failure",
		run = function(_seed: number): unknown
			local warnings = CollectionService:GetTagged("MandatoryTelegraph")
			expect(#warnings == 2, "MANDATORY_TELEGRAPH_COUNT_INVALID")
			for _, warning in ipairs(warnings) do
				expect(warning:IsDescendantOf(root()), "STALE_TELEGRAPH_TAG")
				expect(
					warning:GetAttribute("SkinInvariant") == true,
					"SKIN_TELEGRAPH_VARIANCE_FORBIDDEN"
				)
				expect(
					warning:GetAttribute("TimingScale") == 1,
					"TELEGRAPH_TIMING_VARIANCE_FORBIDDEN"
				)
				expect(
					warning:GetAttribute("ShapeVersion") == "v1",
					"TELEGRAPH_SHAPE_VARIANCE_FORBIDDEN"
				)
			end
			for _, mode in ipairs({ "DesktopHigh", "MobileLow", "ColorAssist", "ReducedMotion" }) do
				expect(
					Config.Quality[mode].mandatoryWarnings == true,
					`MANDATORY_WARNING_HIDDEN:{mode}`
				)
			end
			return { warningCount = #warnings, timingScale = 1, shapeVersion = "v1", modes = 4 }
		end,
	},
	{
		name = "phase-lighting-remains-bright-and-audio-hooks-have-no-untracked-ids",
		class = "happy",
		run = function(_seed: number): unknown
			local minimumBrightness = math.huge
			for _, phase in ipairs({ "Lobby", "Phase1", "Phase2", "Results" }) do
				minimumBrightness = math.min(minimumBrightness, Config.Lighting[phase].brightness)
			end
			expect(minimumBrightness >= 2.4, "PHASE_LIGHTING_TOO_DARK")
			local audioHooks = 0
			for _, cue in pairs(Config.Audio) do
				audioHooks += 1
				expect(cue.assetId == "", "UNTRACKED_AUDIO_ID_FORBIDDEN")
				expect(
					cue.rollOffMin > 0 and cue.rollOffMax > cue.rollOffMin,
					"SPATIAL_AUDIO_RANGE_INVALID"
				)
			end
			expect(audioHooks == 5, "SPATIAL_AUDIO_HOOK_COUNT_INVALID")
			return { minimumBrightness = minimumBrightness, audioHooks = audioHooks }
		end,
	},
	{
		name = "unknown-visual-token-is-rejected-without-mutating-state",
		class = "failure",
		run = function(_seed: number): unknown
			local before = Config.Quality.MobileLow.mandatoryWarnings
			local unknown = Config.Quality.UnknownVisualToken
			expect(unknown == nil, "UNKNOWN_VISUAL_TOKEN_ACCEPTED")
			expect(Config.Quality.MobileLow.mandatoryWarnings == before, "QUALITY_STATE_MUTATED")
			return { rejected = "UnknownVisualToken", mandatoryWarnings = before }
		end,
	},
}

return table.freeze({ name = "presentation", tests = tests })
