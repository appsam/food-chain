--!strict

local StarterGui = game:GetService("StarterGui")

type Insets = { left: number, top: number, right: number, bottom: number }
type Rect = { x: number, y: number, width: number, height: number }
type Settings = { reducedMotion: boolean, colorAssist: boolean, textScale: number }
type DebugSnapshot = {
	mounted: boolean,
	ownedScreenGuis: number,
	ownedRoots: number,
	activeConnections: number,
	duplicateStableIds: { string },
	toastCount: number,
	activeModal: string?,
}
type HandleSnapshot = DebugSnapshot & {
	rawSlotCount: number,
	activeSlotCount: number,
	externalPurchaseCount: number,
	disabledActiveCount: number,
	settings: Settings,
}
type AppHandle = {
	root: ScreenGui,
	getFingerprint: () -> string,
	getLayoutFingerprint: () -> string,
	getSnapshot: () -> HandleSnapshot,
	getSettings: () -> Settings,
	setSettings: (Settings) -> (),
	showModal: (string?) -> string?,
	notify: (string, string, string) -> (),
	advanceTime: (number) -> (),
}
type MountOptions = {
	parent: Instance,
	locale: string,
	viewport: Vector2,
	safeInsets: Insets,
	preview: unknown,
	localizationOverrides: { [string]: string }?,
}
type AppController = {
	mount: (MountOptions) -> AppHandle,
	unmount: () -> (),
	debugSnapshot: () -> DebugSnapshot,
}
type Coverage = {
	ok: boolean,
	visibleKeyCount: number,
	localeCounts: { [string]: number },
	missing: { string },
}
type Diagnostic = { ok: boolean, code: string, locale: string, key: string }
type Localization = {
	translate: (string, string, { [string]: string }?) -> string,
	diagnose: (string, string) -> Diagnostic,
	validateVisibleKeys: ({ string }) -> Coverage,
}
type LayoutReport = {
	ok: boolean,
	supported: boolean,
	reason: string?,
	fingerprint: string,
	safeRect: Rect,
	controls: { [string]: Rect },
	regions: { [string]: Rect },
	issues: { string },
	minimumTouchTarget: number,
}
type TextReport = { fits: boolean, clipped: boolean, lines: number, bounds: Vector2 }
type ViewportSpec = { id: string, name: string, size: Vector2, safeInsets: Insets }
type Layout = {
	Viewports: { ViewportSpec },
	validate: (Vector2, Insets, number) -> LayoutReport,
	measureText: (string, Rect, number) -> TextReport,
}
type OverlayConfig = {
	Priority: { [string]: number },
	ToastSeconds: number,
	NonModal: { [string]: boolean },
	resolve: ({ string }) -> string?,
}
type PreviewState = {
	phaseOne: () -> unknown,
	phaseTwo: (boolean?) -> unknown,
	replacement: () -> unknown,
	visibleKeys: () -> { string },
}
type Tokens = {
	Colors: { [string]: Color3 },
	Radii: { [string]: number },
	Spacing: { [string]: number },
	Typography: { [string]: number },
	Controls: { [string]: number },
	Z: { [string]: number },
	Motion: { [string]: number },
	TextScale: { min: number, default: number, max: number },
}
type Modules = {
	app: AppController,
	localization: Localization,
	layout: Layout,
	overlays: OverlayConfig,
	preview: PreviewState,
	tokens: Tokens,
}

local function expectEqual(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function expect(condition: boolean, label: string)
	if not condition then
		error(label)
	end
end

local function productionModule(name: string): ModuleScript
	local appFolder = StarterGui:FindFirstChild("App")
	local moduleScript = if appFolder then appFolder:FindFirstChild(name) else nil
	if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
		error(`UI_IMPLEMENTATION_ABSENT:{name}`)
	end
	return moduleScript
end

local function loadModules(): Modules
	return {
		app = require(productionModule("AppController")) :: AppController,
		localization = require(productionModule("Localization")) :: Localization,
		layout = require(productionModule("Layout")) :: Layout,
		overlays = require(productionModule("OverlayConfig")) :: OverlayConfig,
		preview = require(productionModule("PreviewState")) :: PreviewState,
		tokens = require(productionModule("DesignTokens")) :: Tokens,
	}
end

local function mountOptions(viewport: Vector2, locale: string, preview: unknown): MountOptions
	return {
		parent = StarterGui,
		locale = locale,
		viewport = viewport,
		safeInsets = { left = 24, top = 24, right = 24, bottom = 24 },
		preview = preview,
	}
end

local function withUnmounted<T>(callback: (Modules) -> T): T
	local modules = loadModules()
	modules.app.unmount()
	local ok, result = pcall(callback, modules)
	modules.app.unmount()
	if not ok then
		error(result)
	end
	return result :: T
end

local function area(rect: Rect): number
	return rect.width * rect.height
end

local tests = {
	{
		name = "mount-unmount-remount-is-idempotent",
		class = "happy",
		run = function(_seed: number): unknown
			return withUnmounted(function(modules: Modules): unknown
				local options =
					mountOptions(Vector2.new(1920, 1080), "en", modules.preview.phaseTwo())
				local first = modules.app.mount(options)
				local firstFingerprint = first.getFingerprint()
				local firstConnections = modules.app.debugSnapshot().activeConnections
				local repeated = modules.app.mount(options)
				expectEqual(repeated.root, first.root, "idempotent mount root")
				local repeatedDebug = modules.app.debugSnapshot()
				expectEqual(repeatedDebug.ownedScreenGuis, 1, "owned screen guis")
				expectEqual(repeatedDebug.ownedRoots, 1, "owned roots")
				expectEqual(repeatedDebug.activeConnections, firstConnections, "connection count")
				expectEqual(#repeatedDebug.duplicateStableIds, 0, "duplicate stable ids")
				modules.app.unmount()
				local unmounted = modules.app.debugSnapshot()
				expectEqual(unmounted.ownedScreenGuis, 0, "screen guis after unmount")
				expectEqual(unmounted.activeConnections, 0, "connections after unmount")
				local remounted = modules.app.mount(options)
				expectEqual(remounted.getFingerprint(), firstFingerprint, "remount fingerprint")
				return {
					firstFingerprint = firstFingerprint,
					remountFingerprint = remounted.getFingerprint(),
					mounts = 3,
					unmounts = 1,
					activeConnections = modules.app.debugSnapshot().activeConnections,
				}
			end)
		end,
	},
	{
		name = "visible-localization-keys-resolve-in-english-and-korean",
		class = "happy",
		run = function(_seed: number): unknown
			local modules = loadModules()
			local keys = modules.preview.visibleKeys()
			local coverage = modules.localization.validateVisibleKeys(keys)
			expect(
				coverage.ok,
				`LOCALIZATION_COVERAGE_FAILED:{table.concat(coverage.missing, "|")}`
			)
			expect(coverage.visibleKeyCount >= 50, "LOCALIZATION_VISIBLE_KEY_COUNT_TOO_SMALL")
			expectEqual(coverage.localeCounts.en, coverage.visibleKeyCount, "English key count")
			expectEqual(coverage.localeCounts.ko, coverage.visibleKeyCount, "Korean key count")
			return coverage
		end,
	},
	{
		name = "unknown-locale-and-key-use-safe-copy-with-test-diagnostics",
		class = "failure",
		run = function(_seed: number): unknown
			local modules = loadModules()
			local unknownKey = "test.unknown.raw.key"
			local rendered = modules.localization.translate("xx-invalid", unknownKey, nil)
			expect(
				string.find(rendered, unknownKey, 1, true) == nil,
				"RAW_KEY_EXPOSED_IN_PRODUCTION_COPY"
			)
			local diagnostic = modules.localization.diagnose("xx-invalid", unknownKey)
			expectEqual(diagnostic.ok, false, "unknown diagnostic status")
			expectEqual(diagnostic.code, "LOCALIZATION_LOCALE_UNKNOWN", "unknown diagnostic code")
			return { rendered = rendered, diagnostic = diagnostic }
		end,
	},
	{
		name = "overlay-priority-keeps-one-modal-and-two-second-state-neutral-toast",
		class = "happy",
		run = function(_seed: number): unknown
			return withUnmounted(function(modules: Modules): unknown
				expectEqual(modules.overlays.NonModal.PHASE_HUD, true, "phase hud nonmodal")
				expectEqual(modules.overlays.ToastSeconds, 2, "toast seconds")
				expectEqual(
					modules.overlays.resolve({ "FULL_BAG_OFFER", "ACTIVE_REPLACE" }),
					"ACTIVE_REPLACE",
					"replace priority"
				)
				expectEqual(
					modules.overlays.resolve({ "SHOP", "PROFILE_STATUS" }),
					"PROFILE_STATUS",
					"profile priority"
				)
				expectEqual(
					modules.overlays.resolve({ "SHOP", "RESULTS" }),
					"RESULTS",
					"results priority"
				)
				expectEqual(
					modules.overlays.resolve({ "SHOP", "NEXT_ROUND_WAIT" }),
					"NEXT_ROUND_WAIT",
					"next round priority"
				)
				local handle = modules.app.mount(
					mountOptions(Vector2.new(1366, 768), "en", modules.preview.phaseTwo())
				)
				local beforeLayout = handle.getLayoutFingerprint()
				handle.notify("server-error", "toast.error.generic", "danger")
				handle.notify("server-error", "toast.error.generic", "danger")
				expectEqual(handle.getSnapshot().toastCount, 1, "deduplicated toast count")
				handle.advanceTime(1.999)
				expectEqual(handle.getSnapshot().toastCount, 1, "toast before deadline")
				handle.advanceTime(0.001)
				expectEqual(handle.getSnapshot().toastCount, 0, "toast at deadline")
				expectEqual(handle.getLayoutFingerprint(), beforeLayout, "toast state neutrality")
				return { activeModal = handle.getSnapshot().activeModal, toastSeconds = 2 }
			end)
		end,
	},
	{
		name = "settings-persist-with-bounded-text-scale-and-stable-control-layout",
		class = "happy",
		run = function(_seed: number): unknown
			return withUnmounted(function(modules: Modules): unknown
				local handle = modules.app.mount(
					mountOptions(Vector2.new(1194, 834), "ko", modules.preview.phaseTwo(true))
				)
				local beforeLayout = handle.getLayoutFingerprint()
				handle.setSettings({ reducedMotion = true, colorAssist = true, textScale = 99 })
				handle.showModal("SETTINGS")
				handle.showModal(nil)
				local settings = handle.getSettings()
				expectEqual(settings.reducedMotion, true, "reduced motion")
				expectEqual(settings.colorAssist, true, "color assist")
				expectEqual(settings.textScale, modules.tokens.TextScale.max, "bounded text scale")
				expectEqual(
					handle.getLayoutFingerprint(),
					beforeLayout,
					"settings layout stability"
				)
				return { settings = settings, layoutFingerprint = beforeLayout }
			end)
		end,
	},
	{
		name = "hud-shell-keeps-six-raw-and-two-active-slots-with-disabled-empty-state",
		class = "happy",
		run = function(_seed: number): unknown
			return withUnmounted(function(modules: Modules): unknown
				local handle = modules.app.mount(
					mountOptions(Vector2.new(1920, 1080), "en", modules.preview.phaseTwo(true))
				)
				local snapshot = handle.getSnapshot()
				expectEqual(snapshot.rawSlotCount, 6, "raw slots")
				expectEqual(snapshot.activeSlotCount, 2, "active slots")
				expectEqual(snapshot.disabledActiveCount, 1, "disabled active slots")
				expectEqual(snapshot.externalPurchaseCount, 0, "external purchase entries")
				return snapshot
			end)
		end,
	},
	{
		name = "required-viewports-pass-safe-area-touch-overlap-and-fit-validation",
		class = "happy",
		run = function(_seed: number): unknown
			local modules = loadModules()
			expectEqual(#modules.layout.Viewports, 4, "required viewport count")
			local reports = {}
			for _, viewport in ipairs(modules.layout.Viewports) do
				local report = modules.layout.validate(viewport.size, viewport.safeInsets, 1)
				expect(report.ok, `{viewport.id}:{table.concat(report.issues, "|")}`)
				expect(report.supported, `{viewport.id}:unsupported`)
				expect(area(report.safeRect) > 0, `{viewport.id}:safe-area-empty`)
				expect(report.minimumTouchTarget >= 48, `{viewport.id}:touch-target-small`)
				table.insert(reports, {
					id = viewport.id,
					name = viewport.name,
					width = viewport.size.X,
					height = viewport.size.Y,
					fingerprint = report.fingerprint,
					controlCount = #report.issues,
					minimumTouchTarget = report.minimumTouchTarget,
				})
			end
			return reports
		end,
	},
	{
		name = "long-korean-test-translation-wraps-without-clipping",
		class = "failure",
		run = function(_seed: number): unknown
			local modules = loadModules()
			local phone = modules.layout.Viewports[3]
			local report =
				modules.layout.validate(phone.size, phone.safeInsets, modules.tokens.TextScale.max)
			local text =
				"획득한 조합을 액티브 슬롯에 장착하려면 기존 조합 하나를 선택하거나 새 조합을 안전하게 폐기하세요"
			local bounds = report.regions.notification
			local measured = modules.layout.measureText(text, bounds, modules.tokens.TextScale.max)
			expect(measured.fits, "LONG_KOREAN_TEXT_DID_NOT_FIT")
			expectEqual(measured.clipped, false, "long Korean clipped")
			expect(measured.lines >= 2 and measured.lines <= 3, "LONG_KOREAN_LINE_COUNT_INVALID")
			return {
				textUtf8Bytes = #text,
				textCodepoints = utf8.len(text),
				region = bounds,
				measurement = {
					fits = measured.fits,
					clipped = measured.clipped,
					lines = measured.lines,
					bounds = { width = measured.bounds.X, height = measured.bounds.Y },
				},
				viewport = phone.name,
			}
		end,
	},
	{
		name = "malformed-layout-inputs-fail-closed-and-bounded",
		class = "failure",
		run = function(_seed: number): unknown
			local modules = loadModules()
			modules.app.unmount()
			local malformedPreview = {
				phase = "BROKEN_PHASE",
				rawSlots = { { id = 99 } },
			}
			local malformedHandle =
				modules.app.mount(mountOptions(Vector2.new(932, 430), "en", malformedPreview))
			local malformedFingerprint = malformedHandle.getFingerprint()
			local malformedSnapshot = malformedHandle.getSnapshot()
			expectEqual(malformedSnapshot.rawSlotCount, 6, "malformed preview fallback raw slots")
			expectEqual(
				malformedSnapshot.activeSlotCount,
				2,
				"malformed preview fallback active slots"
			)
			modules.app.unmount()
			local fallbackFingerprint = modules.app
				.mount(mountOptions(Vector2.new(932, 430), "en", modules.preview.phaseOne()))
				.getFingerprint()
			expectEqual(
				malformedFingerprint,
				fallbackFingerprint,
				"malformed preview fallback tree"
			)
			modules.app.unmount()
			local tiny = modules.layout.validate(
				Vector2.new(0, 1),
				{ left = -9, top = math.huge, right = 8, bottom = 8 },
				-100
			)
			expectEqual(tiny.ok, false, "tiny viewport status")
			expectEqual(tiny.supported, false, "tiny viewport support")
			expectEqual(tiny.reason, "VIEWPORT_TOO_SMALL", "tiny viewport reason")
			local bounded = modules.layout.validate(
				Vector2.new(932, 430),
				{ left = -20, top = -20, right = -20, bottom = -20 },
				100
			)
			expect(bounded.ok, "negative safe inset normalization")
			return {
				tinyReason = tiny.reason,
				boundedFingerprint = bounded.fingerprint,
				malformedPreviewFallback = true,
			}
		end,
	},
	{
		name = "token-system-has-distinct-semantics-focus-radii-and-z-order",
		class = "happy",
		run = function(_seed: number): unknown
			local tokens = loadModules().tokens
			local semantic = {
				tokens.Colors.accent,
				tokens.Colors.success,
				tokens.Colors.warning,
				tokens.Colors.danger,
			}
			for first = 1, #semantic do
				for second = first + 1, #semantic do
					expect(semantic[first] ~= semantic[second], "SEMANTIC_COLOR_COLLISION")
				end
			end
			for name, radius in pairs(tokens.Radii) do
				expect(radius <= 8, `RADIUS_TOO_LARGE:{name}`)
			end
			expect(tokens.Controls.focusStroke >= 2, "FOCUS_STROKE_TOO_SMALL")
			expect(tokens.Controls.touch >= 48, "TOUCH_TARGET_TOO_SMALL")
			expect(
				tokens.Z.modal > tokens.Z.hud and tokens.Z.toast > tokens.Z.modal,
				"Z_ORDER_INVALID"
			)
			expect(tokens.Motion.standard <= 0.3, "MOTION_TOO_SLOW")
			return { radii = tokens.Radii, controls = tokens.Controls, z = tokens.Z }
		end,
	},
	{
		name = "repeated-cancel-resume-leaves-no-owned-root-or-connection",
		class = "failure",
		run = function(_seed: number): unknown
			return withUnmounted(function(modules: Modules): unknown
				for _ = 1, 4 do
					modules.app.mount(
						mountOptions(Vector2.new(932, 430), "ko", modules.preview.phaseOne())
					)
					modules.app.unmount()
				end
				local final = modules.app.debugSnapshot()
				expectEqual(final.ownedScreenGuis, 0, "owned roots after repeated cancel")
				expectEqual(final.activeConnections, 0, "connections after repeated cancel")
				expectEqual(#final.duplicateStableIds, 0, "duplicates after repeated cancel")
				return { mounts = 4, unmounts = 4, final = final }
			end)
		end,
	},
}

return table.freeze({ name = "ui", tests = table.freeze(tests) })
