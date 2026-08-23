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

local function presentationController(): ModuleScript
	local StarterPlayer = game:GetService("StarterPlayer")
	local starterPlayerScripts = StarterPlayer:FindFirstChild("StarterPlayerScripts")
		or error("PRESENTATION_STARTER_PLAYER_SCRIPTS_MISSING")
	local controllers = starterPlayerScripts:FindFirstChild("Controllers")
		or error("PRESENTATION_CONTROLLERS_MISSING")
	local module = controllers:FindFirstChild("PresentationController")
	if module == nil or not module:IsA("ModuleScript") then
		error("PRESENTATION_CONTROLLER_MISSING")
	end
	return module
end

local function soundCount(origin: Instance): number
	local count = 0
	for _, child in ipairs(origin:GetChildren()) do
		if child:IsA("Sound") then
			count += 1
		end
	end
	return count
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
			local readableLabels: { [string]: boolean } = {}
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
				if descendant:IsA("TextLabel") and descendant.Visible then
					readableLabels[descendant.Text] = descendant.TextSize >= 24
				end
			end
			expect(sectors == 4, "SECTOR_IDENTITY_COUNT_INVALID")
			expect(silhouettes == 3, "SILHOUETTE_COUNT_INVALID")
			expect(presentationParts >= 28, "PRESENTATION_PRIMITIVE_COUNT_INVALID")
			for _, expectedLabel in ipairs({
				"TIDE SHELF",
				"SUN QUARRY",
				"MOSS BASIN",
				"EMBER RUINS",
				"RAW INGREDIENT",
				"CRAFTED RECIPE",
				"UTILITY GADGET",
				"TRAP — KEEP CLEAR",
				"ARENA EDGE — MOVES INWARD",
			}) do
				expect(
					readableLabels[expectedLabel] == true,
					`READABLE_LABEL_MISSING:{expectedLabel}`
				)
			end
			return {
				sectors = sectors,
				silhouettes = silhouettes,
				presentationParts = presentationParts,
			}
		end,
	},
	{
		name = "world-landmarks-have-specific-distance-readable-scene-markers",
		class = "happy",
		run = function(_seed: number): unknown
			local world = root()
			local presentation = world:FindFirstChild("Presentation")
			expect(presentation ~= nil, "PRESENTATION_GROUP_MISSING")
			local sectorGroup = if presentation == nil
				then nil
				else presentation:FindFirstChild("SectorIdentities")
			expect(sectorGroup ~= nil, "SECTOR_IDENTITY_GROUP_MISSING")

			local expectedMotifs = {
				TIDE_SHELF = { code = "WAVE_CREST", minimumParts = 7 },
				SUN_QUARRY = { code = "RADIANT_QUARRY", minimumParts = 9 },
				MOSS_BASIN = { code = "CANOPY_BASIN", minimumParts = 7 },
				EMBER_RUINS = { code = "BROKEN_ARCH", minimumParts = 7 },
			}
			local motifParts = 0
			for sectorName, expected in expectedMotifs do
				local sector = if sectorGroup == nil
					then nil
					else sectorGroup:FindFirstChild(sectorName)
				expect(sector ~= nil, `SECTOR_MODEL_MISSING:{sectorName}`)
				local motif = if sector == nil then nil else sector:FindFirstChild("LandmarkMotif")
				expect(motif ~= nil and motif:IsA("Model"), `LANDMARK_MOTIF_MISSING:{sectorName}`)
				if motif ~= nil then
					expect(
						motif:GetAttribute("MotifCode") == expected.code,
						`LANDMARK_MOTIF_CODE_INVALID:{sectorName}`
					)
					expect(
						motif:GetAttribute("ReadableAtDistance") == true,
						`LANDMARK_DISTANCE_MARKER_MISSING:{sectorName}`
					)
					local sectorParts = 0
					for _, descendant in ipairs(motif:GetDescendants()) do
						if descendant:IsA("BasePart") then
							sectorParts += 1
							expect(
								not descendant.CanCollide,
								`LANDMARK_COLLISION_FORBIDDEN:{sectorName}`
							)
							expect(not descendant.CanTouch, `LANDMARK_TOUCH_FORBIDDEN:{sectorName}`)
							expect(not descendant.CanQuery, `LANDMARK_QUERY_FORBIDDEN:{sectorName}`)
						end
					end
					expect(
						sectorParts >= expected.minimumParts,
						`LANDMARK_GEOMETRY_TOO_SPARSE:{sectorName}`
					)
					motifParts += sectorParts
				end
			end

			for _, markerName in ipairs({
				"AltarCrown",
				"TrapWarning",
				"ArenaBoundary",
			}) do
				local marker = if presentation == nil
					then nil
					else presentation:FindFirstChild(markerName, true)
				expect(marker ~= nil, `DISTANCE_MARKER_MISSING:{markerName}`)
				expect(
					marker ~= nil and marker:GetAttribute("ReadableAtDistance") == true,
					`DISTANCE_READABILITY_UNPINNED:{markerName}`
				)
			end
			expect(
				presentation ~= nil and presentation:FindFirstChild("AltarCrownCross") ~= nil,
				"ALTAR_CROWN_CROSS_MISSING"
			)
			for index = 1, 4 do
				for _, prefix in ipairs({ "AltarRib", "AltarFace", "AltarFaceBeacon" }) do
					local altarPart = if presentation == nil
						then nil
						else presentation:FindFirstChild(`{prefix}{index}`)
					expect(altarPart ~= nil, `ALTAR_LANDMARK_PART_MISSING:{prefix}{index}`)
					expect(
						altarPart ~= nil and altarPart:GetAttribute("ReadableAtDistance") == true,
						`ALTAR_LANDMARK_DISTANCE_UNPINNED:{prefix}{index}`
					)
				end
			end
			expect(
				#CollectionService:GetTagged("TrapWarningMarker") == 4,
				"TRAP_PYLON_COUNT_INVALID"
			)
			expect(
				#CollectionService:GetTagged("ArenaBoundaryMarker") == 2,
				"ARENA_BOUNDARY_PYLON_COUNT_INVALID"
			)

			local silhouettes = if presentation == nil
				then nil
				else presentation:FindFirstChild("Silhouettes")
			expect(silhouettes ~= nil, "SILHOUETTE_GROUP_MISSING")
			local readableSilhouettes = 0
			if silhouettes ~= nil then
				for _, child in ipairs(silhouettes:GetChildren()) do
					if child:IsA("Model") and child:GetAttribute("ReadableAtDistance") == true then
						local accent = child:FindFirstChild("CategoryAccent")
						expect(
							accent ~= nil and accent:IsA("BasePart"),
							`SILHOUETTE_ACCENT_MISSING:{child.Name}`
						)
						readableSilhouettes += 1
					end
				end
			end
			expect(readableSilhouettes == 3, "DISTANCE_READABLE_SILHOUETTE_COUNT_INVALID")
			return { motifs = 4, motifParts = motifParts, silhouettes = readableSilhouettes }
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
				expect(warning:IsA("BasePart"), "MANDATORY_TELEGRAPH_NOT_GEOMETRY")
				if warning:IsA("BasePart") then
					local footprint = warning:GetAttribute("Footprint")
					expect(
						type(footprint) == "number" and warning.Size.X >= footprint,
						"TELEGRAPH_FOOTPRINT_NOT_VISIBLE"
					)
				end
				local identityLabel = warning:FindFirstChild("IdentityLabel")
				expect(
					identityLabel ~= nil
						and identityLabel:IsA("BillboardGui")
						and identityLabel.Enabled,
					"MANDATORY_WARNING_LABEL_HIDDEN"
				)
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
			local footprintRails = CollectionService:GetTagged("MandatoryTelegraphFootprint")
			expect(#footprintRails == 8, "MANDATORY_FOOTPRINT_RAIL_COUNT_INVALID")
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
				expect(cue.playback == "local-safe-haptic", "LOCAL_SAFE_CUE_MISSING")
				expect(
					string.sub(cue.manifestPath, 1, 23) == "assets/audio-cues.json#",
					"LOCAL_CUE_MANIFEST_PATH_INVALID"
				)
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
		name = "silhouettes-quality-and-shrink-telegraph-remain-shape-readable",
		class = "happy",
		run = function(_seed: number): unknown
			local shapes: { [string]: boolean } = {}
			local sizes: { [string]: boolean } = {}
			for _, silhouette in ipairs(Config.Silhouettes) do
				shapes[silhouette.bodyShape.Name] = true
				sizes[tostring(silhouette.body)] = true
			end
			local shapeCount = 0
			local sizeCount = 0
			for _ in shapes do
				shapeCount += 1
			end
			for _ in sizes do
				sizeCount += 1
			end
			expect(shapeCount == 3 and sizeCount == 3, "SILHOUETTE_SHAPES_NOT_DISTINCT")
			expect(
				Config.Quality.MobileLow.decorativeDensity
					< Config.Quality.DesktopHigh.decorativeDensity,
				"QUALITY_DENSITY_NOT_REDUCED"
			)
			expect(Config.Quality.MobileLow.mandatoryWarnings, "MOBILE_WARNING_HIDDEN")
			expect(Config.ArenaTelegraph.startRadius == 120, "ARENA_START_RADIUS_INVALID")
			expect(Config.ArenaTelegraph.endRadius == 66, "ARENA_END_RADIUS_INVALID")
			return {
				shapes = shapeCount,
				sizes = sizeCount,
				mobileWarnings = true,
				shrink = "120->66",
			}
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
	{
		name = "unknown-audio-cue-is-rejected-without-sound-side-effect",
		class = "failure",
		run = function(_seed: number): unknown
			local controller = require(presentationController())
			local origin = Instance.new("Part")
			origin.Name = "PresentationAudioGuardProbe"
			origin.Parent = Workspace
			local function probe(cueName: string): (boolean, unknown, unknown, number)
				local before = soundCount(origin)
				local ok, returned, errorCode = pcall(function()
					return controller.playSpatialFeedback(cueName, origin)
				end)
				local after = soundCount(origin)
				return ok, returned, errorCode, after - before
			end
			local ok, returned, errorCode, soundCountDelta = probe("UnknownCue")
			local malformedCue = (nil :: unknown) :: string
			local malformedOk, malformedReturned, malformedErrorCode, malformedSoundCountDelta =
				probe(malformedCue)
			origin:Destroy()
			expect(ok, `UNKNOWN_AUDIO_CUE_UNHANDLED:{tostring(returned)}`)
			expect(returned == false, "UNKNOWN_AUDIO_CUE_RETURNED_TRUE")
			expect(errorCode == "UNKNOWN_AUDIO_CUE", "UNKNOWN_AUDIO_CUE_DIAGNOSTIC_MISSING")
			expect(soundCountDelta == 0, "UNKNOWN_AUDIO_CUE_CREATED_SOUND")
			expect(malformedOk, `MALFORMED_AUDIO_CUE_UNHANDLED:{tostring(malformedReturned)}`)
			expect(malformedReturned == false, "MALFORMED_AUDIO_CUE_RETURNED_TRUE")
			expect(
				malformedErrorCode == "UNKNOWN_AUDIO_CUE",
				"MALFORMED_AUDIO_CUE_DIAGNOSTIC_MISSING"
			)
			expect(malformedSoundCountDelta == 0, "MALFORMED_AUDIO_CUE_CREATED_SOUND")
			return {
				returned = returned,
				errorCode = errorCode,
				soundCountDelta = soundCountDelta,
				malformedReturned = malformedReturned,
				malformedErrorCode = malformedErrorCode,
				malformedSoundCountDelta = malformedSoundCountDelta,
			}
		end,
	},
}

return table.freeze({ name = "presentation", tests = tests })
