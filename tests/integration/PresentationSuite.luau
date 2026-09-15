--!strict

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Presentation.PresentationConfig)
local AppController = require(StarterGui.App.AppController)
local HudView = require(StarterGui.App.HudView)
local Layout = require(StarterGui.App.Layout)
local PreviewState = require(StarterGui.App.PreviewState)
type Rect = { x: number, y: number, width: number, height: number }

local function expect(value: boolean, code: string)
	if not value then
		error(code)
	end
end

local function right(item: Rect): number
	return item.x + item.width
end

local function bottom(item: Rect): number
	return item.y + item.height
end

local function contained(item: Rect, container: Rect): boolean
	return item.x >= container.x
		and item.y >= container.y
		and right(item) <= right(container)
		and bottom(item) <= bottom(container)
end

local function overlaps(first: Rect, second: Rect): boolean
	return first.x < right(second)
		and right(first) > second.x
		and first.y < bottom(second)
		and bottom(first) > second.y
end

local function assertOffsetBounds(instance: Instance, expected: Rect, id: string)
	expect(instance:IsA("GuiObject"), `HUD_INSTANCE_NOT_GUI:{id}`)
	if instance:IsA("GuiObject") then
		expect(instance.Position.X.Offset == expected.x, `HUD_X_MISMATCH:{id}`)
		expect(instance.Position.Y.Offset == expected.y, `HUD_Y_MISMATCH:{id}`)
		expect(instance.Size.X.Offset == expected.width, `HUD_WIDTH_MISMATCH:{id}`)
		expect(instance.Size.Y.Offset == expected.height, `HUD_HEIGHT_MISMATCH:{id}`)
	end
end

local function renderedBounds(instance: GuiObject, origin: Vector2, parentSize: Vector2): Rect
	local width = parentSize.X * instance.Size.X.Scale + instance.Size.X.Offset
	local height = parentSize.Y * instance.Size.Y.Scale + instance.Size.Y.Offset
	return {
		x = origin.X
			+ parentSize.X * instance.Position.X.Scale
			+ instance.Position.X.Offset
			- width * instance.AnchorPoint.X,
		y = origin.Y
			+ parentSize.Y * instance.Position.Y.Scale
			+ instance.Position.Y.Offset
			- height * instance.AnchorPoint.Y,
		width = width,
		height = height,
	}
end

local function assertRenderedHudContained(parent: GuiObject, safeRect: Rect)
	local function visit(container: GuiObject, origin: Vector2, parentSize: Vector2)
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("GuiObject") then
				local bounds = renderedBounds(child, origin, parentSize)
				expect(
					contained(bounds, safeRect),
					`PHONE_HUD_RENDERED_CHILD_OUTSIDE_SAFE_VIEWPORT:{child.Name}`
				)
				visit(
					child,
					Vector2.new(bounds.x, bounds.y),
					Vector2.new(bounds.width, bounds.height)
				)
			end
		end
	end
	visit(
		parent,
		Vector2.new(parent.Position.X.Offset, parent.Position.Y.Offset),
		Vector2.new(parent.Size.X.Offset, parent.Size.Y.Offset)
	)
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
		name = "desktop-sector-signs-and-mobile-hud-backing-baseline-remain-visible",
		class = "happy",
		run = function(_seed: number): unknown
			local world = root()
			local visibleSigns = 0
			for _, sectorCode in ipairs({ "TIDE_SHELF", "SUN_QUARRY", "MOSS_BASIN", "EMBER_RUINS" }) do
				local sector = world:FindFirstChild(sectorCode, true)
				local panel = if sector == nil
					then nil
					else sector:FindFirstChild("SectorSignPanel")
				local titleGlyphs = 0
				if sector ~= nil then
					for _, descendant in sector:GetDescendants() do
						if descendant:GetAttribute("PhysicalGlyphGroup") == "SectorTitle" then
							titleGlyphs += 1
						end
					end
				end
				expect(
					panel ~= nil and panel:IsA("BasePart"),
					`SECTOR_SIGN_PANEL_MISSING:{sectorCode}`
				)
				expect(titleGlyphs >= 20, `SECTOR_SIGN_TITLE_MISSING:{sectorCode}`)
				if titleGlyphs >= 20 then
					visibleSigns += 1
				end
			end

			local viewport = Vector2.new(896, 394)
			local report =
				Layout.validate(viewport, { left = 0, top = 58, right = 0, bottom = 0 }, 1)
			local screen = Instance.new("ScreenGui")
			local connections: { RBXScriptConnection } = {}
			HudView.build(screen, report, PreviewState.phaseTwo(), function(key: string): string
				return key
			end, function(connection: RBXScriptConnection)
				table.insert(connections, connection)
			end, function(_visible: boolean, _copy: string, _bounds: Rect) end, {
				onModal = function(_modal: string) end,
				onNotify = function(_id: string, _key: string, _tone: string) end,
			})
			for _, id in ipairs({ "hud.workflow.gadget.backing", "hud.workflow.utility.backing" }) do
				local backing = screen:FindFirstChild(id, true)
				expect(backing ~= nil and backing:IsA("Frame"), `MOBILE_HUD_BACKING_MISSING:{id}`)
			end
			for _, connection in connections do
				connection:Disconnect()
			end
			screen:Destroy()
			return { desktopSigns = visibleSigns, mobileHudBackings = 2 }
		end,
	},
	{
		name = "phone-signs-warnings-and-waiting-launch-are-rendered-readably",
		class = "happy",
		run = function(_seed: number): unknown
			local world = root()
			for _, sectorCode in ipairs({ "TIDE_SHELF", "SUN_QUARRY", "MOSS_BASIN", "EMBER_RUINS" }) do
				local sector = world:FindFirstChild(sectorCode, true)
				local panel = if sector == nil
					then nil
					else sector:FindFirstChild("SectorSignPanel")
				local titleGlyphs = 0
				local routeGlyphs = 0
				if sector ~= nil then
					for _, descendant in sector:GetDescendants() do
						if descendant:GetAttribute("PhysicalGlyphGroup") == "SectorTitle" then
							titleGlyphs += 1
						elseif descendant:GetAttribute("PhysicalGlyphGroup") == "SectorRoute" then
							routeGlyphs += 1
						end
					end
				end
				expect(
					panel ~= nil
						and panel:IsA("BasePart")
						and panel.Size.X >= 58
						and panel.Size.Y >= 30,
					`PHONE_SIGN_PANEL_TOO_SMALL:{sectorCode}`
				)
				expect(titleGlyphs >= 20, `PHONE_SIGN_TITLE_TOO_SMALL:{sectorCode}`)
				expect(routeGlyphs >= 20, `PHONE_SIGN_WAYFINDING_TOO_SMALL:{sectorCode}`)
			end

			local trap = world:FindFirstChild("TrapWarning", true)
			local warningPanel = world:FindFirstChild("TrapWarningPanel", true)
			local warningGlyphs = 0
			for _, descendant in world:GetDescendants() do
				if descendant:GetAttribute("PhysicalGlyphOwner") == "TrapWarningPanel" then
					warningGlyphs += 1
				end
			end
			expect(
				trap ~= nil and trap:IsA("BasePart") and trap.Position.Magnitude >= 86,
				"ALTAR_TRAP_WARNING_REGION_OVERLAP"
			)
			expect(
				warningPanel ~= nil and warningPanel:IsA("BasePart"),
				"MANDATORY_WARNING_PANEL_MISSING"
			)
			expect(warningGlyphs >= 20, "PHONE_WARNING_TEXT_TOO_SMALL")

			local viewport = Vector2.new(896, 394)
			local parent = Instance.new("Folder")
			local mountedOk, mountedOrError = pcall(function()
				local handle = AppController.mount({
					parent = parent,
					locale = "en",
					viewport = viewport,
					safeInsets = { left = 0, top = 58, right = 0, bottom = 0 },
					preview = PreviewState.waiting(),
				})
				local launchTitle = handle.root:FindFirstChild("launch.title", true)
				local launchTagline = handle.root:FindFirstChild("launch.tagline", true)
				local modalHost = handle.root:FindFirstChild("app.modal-host", true)
				expect(
					launchTitle ~= nil
						and launchTitle:IsA("TextLabel")
						and launchTitle.Text == "FOOD CHAIN",
					"WAITING_LAUNCH_TITLE_NOT_RENDERED"
				)
				expect(
					launchTagline ~= nil
						and launchTagline:IsA("TextLabel")
						and launchTagline.Text == "COLLECT • CRAFT • CONTEST",
					"WAITING_LAUNCH_TAGLINE_NOT_RENDERED"
				)
				expect(
					modalHost ~= nil and modalHost:IsA("GuiObject") and not modalHost.Visible,
					"WAITING_LAUNCH_COPY_OCCLUDED_BY_MODAL"
				)
			end)
			AppController.unmount()
			parent:Destroy()
			if not mountedOk then
				error(mountedOrError)
			end
			return { phoneSigns = 4, warningPanel = true, launchCopy = true }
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
				local warningPanelName = if warning.Name == "TrapWarning"
					then "TrapWarningPanel"
					else "ArenaBoundaryWarningPanel"
				local warningPanel = root():FindFirstChild(warningPanelName, true)
				local warningGlyphs = 0
				for _, descendant in root():GetDescendants() do
					if descendant:GetAttribute("PhysicalGlyphOwner") == warningPanelName then
						warningGlyphs += 1
					end
				end
				expect(
					warningPanel ~= nil and warningPanel:IsA("BasePart") and warningGlyphs >= 20,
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
	{
		name = "desktop-runtime-insets-reserve-core-ui-and-viewport-edges",
		class = "happy",
		run = function(_seed: number): unknown
			local viewport = Vector2.new(1290, 1080)
			local insets = Layout.runtimeInsets(viewport, Vector2.new(0, 96), Vector2.new(0, 0))
			expect(insets.left == 24, "DESKTOP_LEFT_EDGE_NOT_RESERVED")
			expect(insets.top == 120, "DESKTOP_CHAT_CLEARANCE_NOT_RESERVED")
			expect(insets.right == 24, "DESKTOP_RIGHT_EDGE_NOT_RESERVED")
			expect(insets.bottom == 24, "DESKTOP_BOTTOM_EDGE_NOT_RESERVED")

			local report = Layout.validate(viewport, insets, 1)
			expect(report.ok, `DESKTOP_RUNTIME_LAYOUT_INVALID:{table.concat(report.issues, "|")}`)
			for name, control in pairs(report.controls) do
				expect(
					contained(control, report.safeRect),
					`DESKTOP_RUNTIME_CONTROL_OUTSIDE_SAFE_AREA:{name}`
				)
			end

			local compactInsets =
				Layout.runtimeInsets(Vector2.new(896, 394), Vector2.new(0, 58), Vector2.new(0, 0))
			expect(compactInsets.left == 0, "COMPACT_LEFT_INSET_REGRESSION")
			expect(compactInsets.top == 58, "COMPACT_TOP_INSET_REGRESSION")
			expect(compactInsets.right == 0, "COMPACT_RIGHT_INSET_REGRESSION")
			expect(compactInsets.bottom == 0, "COMPACT_BOTTOM_INSET_REGRESSION")
			return { desktop = insets, compact = compactInsets, safeRect = report.safeRect }
		end,
	},
	{
		name = "phone-landscape-hud-rendering-remains-contained-and-expresses-phase-priority",
		class = "happy",
		run = function(_seed: number): unknown
			local viewport = Vector2.new(749, 361)
			local report =
				Layout.validate(viewport, { left = 0, top = 0, right = 0, bottom = 0 }, 1)
			expect(report.ok, `PHONE_HUD_LAYOUT_INVALID:{table.concat(report.issues, "|")}`)
			local screen = Instance.new("ScreenGui")
			local host = Instance.new("Frame")
			host.Position = UDim2.fromOffset(-62, -20)
			host.Size = UDim2.fromOffset(viewport.X, viewport.Y)
			host.BackgroundTransparency = 1
			host.Parent = screen
			local connections: { RBXScriptConnection } = {}
			local tooltipAnchor: Rect? = nil
			local function buildPreview(preview: Preview)
				for _, child in host:GetChildren() do
					child:Destroy()
				end
				HudView.build(host, report, preview, function(key: string): string
					return key
				end, function(connection: RBXScriptConnection)
					table.insert(connections, connection)
				end, function(visible: boolean, _copy: string, bounds: Rect)
					if visible then
						tooltipAnchor = bounds
					end
				end, {
					onModal = function(_modal: string) end,
					onNotify = function(_id: string, _key: string, _tone: string) end,
				})
				assertRenderedHudContained(host, {
					x = 0,
					y = 0,
					width = viewport.X,
					height = viewport.Y,
				})
			end

			buildPreview(PreviewState.phaseOne())
			local phaseOneProgress = host:FindFirstChild("hud.ingredients.progress.value", true)
			expect(
				phaseOneProgress ~= nil
					and phaseOneProgress:IsA("TextLabel")
					and phaseOneProgress.Text == "6 / 6",
				"PHASE_ONE_INGREDIENT_PROGRESS_INVALID"
			)
			expect(
				host:FindFirstChild("hud.control.interact.priority", true) ~= nil,
				"PHASE_ONE_INTERACT_PRIORITY_MISSING"
			)
			expect(
				host:FindFirstChild("hud.control.context.priority", true) ~= nil,
				"PHASE_ONE_CONTEXT_PRIORITY_MISSING"
			)
			expect(
				host:FindFirstChild("hud.control.attack.priority", true) == nil,
				"PHASE_ONE_COMBAT_PRIORITY_VISIBLE"
			)

			buildPreview(PreviewState.phaseTwo(true))
			local phaseTwoProgress = host:FindFirstChild("hud.ingredients.progress.value", true)
			local progressFill = host:FindFirstChild("hud.ingredients.progress.fill", true)
			expect(
				phaseTwoProgress ~= nil
					and phaseTwoProgress:IsA("TextLabel")
					and phaseTwoProgress.Text == "6 / 6",
				"PHASE_TWO_INGREDIENT_PROGRESS_INVALID"
			)
			expect(
				progressFill ~= nil
					and progressFill:IsA("Frame")
					and progressFill.BackgroundTransparency == 0.55,
				"PHASE_TWO_INGREDIENT_PROGRESS_NOT_MUTED"
			)
			expect(
				host:FindFirstChild("hud.control.activeOne.ready", true) ~= nil,
				"PHASE_TWO_ACTIVE_READY_MISSING"
			)
			expect(
				host:FindFirstChild("hud.control.dash.ready", true) ~= nil,
				"PHASE_TWO_DASH_READY_MISSING"
			)
			expect(
				host:FindFirstChild("hud.control.attack.priority", true) ~= nil,
				"PHASE_TWO_COMBAT_PRIORITY_MISSING"
			)
			expect(
				host:FindFirstChild("hud.control.interact.priority", true) == nil,
				"PHASE_TWO_OBJECTIVE_PRIORITY_VISIBLE"
			)
			local attack = host:FindFirstChild("hud.control.attack", true)
			expect(
				attack ~= nil and attack:IsA("TextButton"),
				"PHONE_TOOLTIP_ATTACK_CONTROL_MISSING"
			)
			if attack ~= nil and attack:IsA("TextButton") then
				GuiService.SelectedObject = attack
				local expected = report.controls.attack
				expect(tooltipAnchor ~= nil, "PHONE_TOOLTIP_CALLBACK_NOT_EMITTED")
				if tooltipAnchor ~= nil then
					expect(
						tooltipAnchor.x == expected.x
							and tooltipAnchor.y == expected.y
							and tooltipAnchor.width == expected.width
							and tooltipAnchor.height == expected.height,
						"PHONE_TOOLTIP_ANCHOR_NOT_IN_ROOT_COORDINATES"
					)
				end
				GuiService.SelectedObject = nil
			end

			for _, connection in connections do
				connection:Disconnect()
			end
			screen:Destroy()
			return {
				viewport = viewport,
				offset = Vector2.new(-62, -20),
				phaseOne = "6 / 6",
				phaseTwo = "6 / 6",
			}
		end,
	},
	{
		name = "iphone-xr-landscape-hud-reflows-within-the-safe-viewport",
		class = "happy",
		run = function(_seed: number): unknown
			local viewport = Vector2.new(801, 392)
			local safeInsets = { left = 44, top = 0, right = 44, bottom = 0 }
			local observations = {}
			for _, scenario in ipairs({
				{ id = "normal", textScale = 1 },
				{ id = "reduced-motion", textScale = 1.15 },
			}) do
				local report = Layout.validate(viewport, safeInsets, scenario.textScale)
				expect(report.supported, `IPHONE_XR_UNSUPPORTED:{scenario.id}`)
				expect(
					report.ok,
					`IPHONE_XR_LAYOUT_INVALID:{scenario.id}:{table.concat(report.issues, "|")}`
				)

				for name, control in pairs(report.controls) do
					expect(
						contained(control, report.safeRect),
						`IPHONE_XR_CONTROL_OUTSIDE_SAFE_AREA:{scenario.id}:{name}`
					)
					for otherName, otherControl in pairs(report.controls) do
						if name < otherName then
							expect(
								not overlaps(control, otherControl),
								`IPHONE_XR_CONTROL_OVERLAP:{scenario.id}:{name}:{otherName}`
							)
						end
					end
				end

				for name, region in pairs(report.regions) do
					expect(
						contained(region, report.safeRect),
						`IPHONE_XR_REGION_OUTSIDE_SAFE_AREA:{scenario.id}:{name}`
					)
				end
				for _, copyRegion in ipairs({
					report.regions.ingredientLabel,
					report.regions.gadgetCopy,
					report.regions.utilityCopy,
				}) do
					for controlName, control in pairs(report.controls) do
						expect(
							not overlaps(copyRegion, control),
							`IPHONE_XR_COPY_OVERLAPS_CONTROL:{scenario.id}:{controlName}`
						)
					end
					expect(
						not overlaps(copyRegion, report.regions.notification),
						`IPHONE_XR_COPY_OVERLAPS_WARNING:{scenario.id}`
					)
				end
				expect(
					contained(report.regions.modal, report.safeRect),
					`IPHONE_XR_MODAL_OUTSIDE_SAFE_AREA:{scenario.id}`
				)

				local screen = Instance.new("ScreenGui")
				local connections: { RBXScriptConnection } = {}
				HudView.build(screen, report, PreviewState.phaseTwo(), function(key: string): string
					return key
				end, function(connection: RBXScriptConnection)
					table.insert(connections, connection)
				end, function(_visible: boolean, _copy: string, _bounds: Rect) end, {
					onModal = function(_modal: string) end,
					onNotify = function(_id: string, _key: string, _tone: string) end,
				})
				for id, expected in pairs({
					["hud.ingredients.label"] = report.regions.ingredientLabel,
					["hud.workflow.gadget"] = report.regions.gadgetCopy,
					["hud.workflow.utility"] = report.regions.utilityCopy,
				}) do
					local instance = screen:FindFirstChild(id, true)
					expect(instance ~= nil, `IPHONE_XR_HUD_LABEL_MISSING:{scenario.id}:{id}`)
					if instance ~= nil then
						assertOffsetBounds(instance, expected, id)
					end
				end
				for _, connection in connections do
					connection:Disconnect()
				end
				screen:Destroy()
				table.insert(observations, {
					id = scenario.id,
					mode = report.mode,
					fingerprint = report.fingerprint,
					safeRect = report.safeRect,
				})
			end
			return observations
		end,
	},
	{
		name = "iphone-xr-runtime-gui-inset-keeps-the-bottom-hud-visible",
		class = "happy",
		run = function(_seed: number): unknown
			local viewport = Vector2.new(896, 394)
			local guiInsets = { left = 0, top = 58, right = 0, bottom = 0 }
			local report = Layout.validate(viewport, guiInsets, 1)
			expect(report.supported, `IPHONE_XR_GUI_INSET_UNSUPPORTED:{report.reason or "unknown"}`)
			expect(report.ok, `IPHONE_XR_GUI_INSET_INVALID:{table.concat(report.issues, "|")}`)
			expect(report.safeRect.y == guiInsets.top, "IPHONE_XR_GUI_INSET_NOT_APPLIED")
			expect(report.mode == "compact-landscape", "IPHONE_XR_GUI_INSET_MODE_REGRESSION")
			for name, control in pairs(report.controls) do
				expect(
					contained(control, report.safeRect),
					`IPHONE_XR_RUNTIME_CONTROL_OUTSIDE_SAFE_AREA:{name}`
				)
			end
			for _, copyRegion in ipairs({
				report.regions.ingredientLabel,
				report.regions.gadgetCopy,
				report.regions.utilityCopy,
			}) do
				for controlName, control in pairs(report.controls) do
					expect(
						not overlaps(copyRegion, control),
						`IPHONE_XR_RUNTIME_COPY_OVERLAPS_CONTROL:{controlName}`
					)
				end
			end

			local parent = Instance.new("Folder")
			local mountedOk, mountedOrError = pcall(function()
				local handle = AppController.mount({
					parent = parent,
					locale = "en",
					viewport = viewport,
					safeInsets = guiInsets,
					preview = PreviewState.phaseTwo(),
				})
				expect(handle.root.IgnoreGuiInset, "IPHONE_XR_RUNTIME_GUI_INSET_NOT_MANUAL")
				expect(
					handle.root.ScreenInsets == Enum.ScreenInsets.None,
					"IPHONE_XR_RUNTIME_SCREEN_INSETS_NOT_DISABLED"
				)
				assertOffsetBounds(
					handle.root:FindFirstChild("hud.ingredients.label", true)
						or error("IPHONE_XR_RUNTIME_INGREDIENTS_LABEL_MISSING"),
					report.regions.ingredientLabel,
					"hud.ingredients.label"
				)
			end)
			AppController.unmount()
			parent:Destroy()
			if not mountedOk then
				error(mountedOrError)
			end
			return {
				safeRect = report.safeRect,
				mode = report.mode,
				fingerprint = report.fingerprint,
			}
		end,
	},
	{
		name = "physical-size-phone-runtime-inset-stays-compact-and-contained",
		class = "happy",
		run = function(_seed: number): unknown
			local viewport = Vector2.new(750, 361)
			local guiInsets = { left = 0, top = 58, right = 0, bottom = 0 }
			local report = Layout.validate(viewport, guiInsets, 1)
			expect(report.supported, `PHYSICAL_PHONE_UNSUPPORTED:{report.reason or "unknown"}`)
			expect(report.ok, `PHYSICAL_PHONE_LAYOUT_INVALID:{table.concat(report.issues, "|")}`)
			expect(report.mode == "compact-landscape", "PHYSICAL_PHONE_MODE_REGRESSION")
			expect(report.safeRect.width == 750, "PHYSICAL_PHONE_SAFE_WIDTH_REGRESSION")
			expect(report.safeRect.height == 303, "PHYSICAL_PHONE_SAFE_HEIGHT_REGRESSION")
			for name, control in pairs(report.controls) do
				expect(
					contained(control, report.safeRect),
					`PHYSICAL_PHONE_CONTROL_OUTSIDE_SAFE_AREA:{name}`
				)
			end
			for name, region in pairs(report.regions) do
				expect(
					contained(region, report.safeRect),
					`PHYSICAL_PHONE_REGION_OUTSIDE_SAFE_AREA:{name}`
				)
			end
			expect(
				right(report.regions.phase) <= report.regions.score.x - 12,
				"PHYSICAL_PHONE_PHASE_SCORE_GAP_REGRESSION"
			)
			return { mode = report.mode, safeRect = report.safeRect }
		end,
	},
}

return table.freeze({ name = "presentation", tests = tests })
