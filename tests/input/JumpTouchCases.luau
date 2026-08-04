--!strict

local Support = require(script.Parent.TestSupport)

type JumpPolicy = {
	apply: (string, Humanoid, GuiObject?) -> (),
	allowsVoluntary: (string) -> boolean,
}
type Gate = {
	begin: (string) -> boolean,
	finish: (string) -> (),
	reset: () -> (),
	count: () -> number,
}
type GateModule = { new: (number) -> Gate }
type Insets = { left: number, top: number, right: number, bottom: number }
type Rect = { x: number, y: number, width: number, height: number }
type LayoutReport = {
	ok: boolean,
	controls: { [string]: Rect },
	issues: { string },
	mode: string,
}
type Layout = {
	Viewports: {
		{
			id: string,
			size: Vector2,
			safeInsets: Insets,
		}
	},
	validate: (Vector2, Insets, number) -> LayoutReport,
}
type RawSlot = { labelKey: string, count: number, tone: string }
type ActiveSlot = { labelKey: string, tone: string, enabled: boolean }
type Device = "Desktop" | "Gamepad" | "Touch"
type BindingPhase = "Any" | "Phase1" | "Phase2"
type Command =
	"MoveForward"
	| "MoveLeft"
	| "MoveBackward"
	| "MoveRight"
	| "Move"
	| "Camera"
	| "Attack"
	| "Dash"
	| "Active1"
	| "Active2"
	| "Interact"
	| "Phase1Gadget"
	| "Phase2Utility"
	| "Compass"
	| "Inventory"
type Binding = {
	command: Command,
	device: Device,
	physical: string,
	phase: BindingPhase,
}
type ActionMap = { Bindings: { Binding } }
type Preview = {
	health: number,
	maxHealth: number,
	phase: string,
	phaseKey: string,
	phaseStatusKey: string,
	timer: string,
	score: number,
	rawSlots: { RawSlot? },
	activeSlots: { ActiveSlot? },
	contextLabelKey: string,
	contextTooltipKey: string,
}
type HudView = {
	build: (
		Instance,
		LayoutReport,
		Preview,
		(string) -> string,
		(RBXScriptConnection) -> (),
		(boolean, string, Rect) -> (),
		{ onModal: (string) -> (), onNotify: (string, string, string) -> () }
	) -> {
		rawSlotCount: number,
		activeSlotCount: number,
		disabledActiveCount: number,
		externalPurchaseCount: number,
	},
}
type InputController = { resolveTouchControl: (string, string) -> Command? }

local function actionMapModule(): ActionMap
	local loaded = require(Support.shared({ "Input", "ActionMap" }))
	if type(loaded) ~= "table" or type(loaded.Bindings) ~= "table" then
		error("TODO6_ACTION_MAP_EXPORT_INVALID")
	end
	local actionMap: ActionMap = loaded
	return actionMap
end

local function jumpPolicy(): JumpPolicy
	local loaded = require(Support.shared({ "Input", "JumpPolicy" }))
	if
		type(loaded) ~= "table"
		or type(loaded.apply) ~= "function"
		or type(loaded.allowsVoluntary) ~= "function"
	then
		error("TODO6_JUMP_POLICY_EXPORT_INVALID")
	end
	local policy: JumpPolicy = loaded
	return policy
end

local function gateModule(): GateModule
	local loaded = require(Support.shared({ "Input", "TouchContactGate" }))
	if type(loaded) ~= "table" or type(loaded.new) ~= "function" then
		error("TODO6_TOUCH_GATE_EXPORT_INVALID")
	end
	local module: GateModule = loaded
	return module
end

local function layoutModule(): Layout
	local loaded = require(Support.layout())
	if
		type(loaded) ~= "table"
		or type(loaded.Viewports) ~= "table"
		or type(loaded.validate) ~= "function"
	then
		error("TODO6_LAYOUT_EXPORT_INVALID")
	end
	local layout: Layout = loaded
	return layout
end

local function hudViewModule(): HudView
	local moduleScript = Support.moduleAt(game:GetService("StarterGui"), { "App", "HudView" })
	local loaded = require(moduleScript)
	if type(loaded) ~= "table" or type(loaded.build) ~= "function" then
		error("TODO6_HUD_VIEW_EXPORT_INVALID")
	end
	local hudView: HudView = loaded
	return hudView
end

local function inputController(): InputController
	local loaded = require(Support.controller("InputController"))
	if type(loaded) ~= "table" or type(loaded.resolveTouchControl) ~= "function" then
		error("TODO6_INPUT_CONTROLLER_EXPORT_INVALID")
	end
	local controller: InputController = loaded
	return controller
end

local function preview(): Preview
	return {
		health = 100,
		maxHealth = 100,
		phase = "PHASE_1",
		phaseKey = "phase.one",
		phaseStatusKey = "status.ready",
		timer = "02:00",
		score = 0,
		rawSlots = {},
		activeSlots = {
			{ labelKey = "control.activeOne", tone = "warning", enabled = true },
			{ labelKey = "control.activeTwo", tone = "accent", enabled = true },
		},
		contextLabelKey = "control.context",
		contextTooltipKey = "tooltip.context",
	}
end

return {
	{
		name = "phase-one-jump-is-restored-and-phase-two-voluntary-jump-is-hidden",
		class = "happy",
		run = function(_seed: number): unknown
			local policy = jumpPolicy()
			local humanoid = Instance.new("Humanoid")
			local jumpButton = Instance.new("TextButton")
			policy.apply("Phase2", humanoid, jumpButton)
			Support.equal(policy.allowsVoluntary("Phase2"), false, "phase two voluntary jump")
			Support.equal(
				humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping),
				false,
				"jump state"
			)
			Support.equal(jumpButton.Visible, false, "touch jump hidden")
			policy.apply("Phase1", humanoid, jumpButton)
			Support.equal(policy.allowsVoluntary("Phase1"), true, "phase one voluntary jump")
			Support.equal(
				humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping),
				true,
				"jump restored"
			)
			Support.equal(jumpButton.Visible, true, "touch jump restored")
			humanoid:Destroy()
			jumpButton:Destroy()
			return { phaseOne = true, phaseTwo = false, touchHidden = true }
		end,
	},
	{
		name = "phase-two-jump-policy-preserves-physics-and-knockback-states",
		class = "failure",
		run = function(_seed: number): unknown
			local policy = jumpPolicy()
			local humanoid = Instance.new("Humanoid")
			local root = Instance.new("Part")
			root.AssemblyLinearVelocity = Vector3.new(11, 29, -7)
			policy.apply("Phase2", humanoid, nil)
			Support.equal(
				humanoid:GetStateEnabled(Enum.HumanoidStateType.Freefall),
				true,
				"freefall"
			)
			Support.equal(
				humanoid:GetStateEnabled(Enum.HumanoidStateType.FallingDown),
				true,
				"falling"
			)
			Support.equal(humanoid:GetStateEnabled(Enum.HumanoidStateType.Running), true, "ramps")
			Support.equal(
				root.AssemblyLinearVelocity,
				Vector3.new(11, 29, -7),
				"knockback velocity"
			)
			humanoid:Destroy()
			root:Destroy()
			return { gravity = true, ramps = true, falls = true, knockback = true }
		end,
	},
	{
		name = "third-required-touch-contact-is-rejected-deterministically",
		class = "failure",
		run = function(_seed: number): unknown
			local gate = gateModule().new(2)
			Support.equal(gate.begin("touch-a"), true, "first touch")
			Support.equal(gate.begin("touch-b"), true, "second touch")
			Support.equal(gate.begin("touch-c"), false, "third touch")
			Support.equal(gate.count(), 2, "accepted contact count")
			gate.finish("touch-a")
			Support.equal(gate.begin("touch-c"), true, "released capacity")
			gate.reset()
			Support.equal(gate.count(), 0, "reset contacts")
			return { limit = 2, thirdRejected = true }
		end,
	},
	{
		name = "touch-controls-use-token-sizes-and-safe-area-layout",
		class = "happy",
		run = function(_seed: number): unknown
			local layout = layoutModule()
			local observations = {}
			for _, viewport in layout.Viewports do
				local report = layout.validate(viewport.size, viewport.safeInsets, 1)
				Support.expect(report.ok, `{viewport.id}:{table.concat(report.issues, "|")}`)
				Support.equal(report.controls.attack.width, 72, "attack size")
				Support.equal(report.controls.interact.width, 64, "interact size")
				for _, name in ipairs({ "dash", "activeOne", "activeTwo", "context", "compass" }) do
					Support.equal(report.controls[name].width, 56, `{name} size`)
				end
				table.insert(observations, viewport.id)
			end
			return { viewports = observations, safeArea = true }
		end,
	},
	{
		name = "action-map-touch-controls-are-mounted-actionable-and-bound-on-phone-and-tablet",
		class = "happy",
		run = function(_seed: number): unknown
			local actionMap = actionMapModule()
			local layout = layoutModule()
			local hudView = hudViewModule()
			local controller = inputController()
			local touchBindings: { Binding } = {}
			for _, binding in actionMap.Bindings do
				if
					binding.device == "Touch"
					and string.sub(binding.physical, 1, #"hud.control.") == "hud.control."
				then
					table.insert(touchBindings, binding)
				end
			end
			Support.equal(#touchBindings, 9, "ActionMap mounted touch binding count")
			local mountedViewports = {}
			for _, viewport in layout.Viewports do
				if
					string.find(viewport.id, "phone", 1, true)
					or string.find(viewport.id, "tablet", 1, true)
				then
					local report = layout.validate(viewport.size, viewport.safeInsets, 1)
					Support.expect(report.ok, `{viewport.id}:{table.concat(report.issues, "|")}`)
					local screen = Instance.new("ScreenGui")
					local connections: { RBXScriptConnection } = {}
					hudView.build(screen, report, preview(), function(key: string): string
						return key
					end, function(connection: RBXScriptConnection)
						table.insert(connections, connection)
					end, function(_visible: boolean, _copy: string, _bounds: Rect) end, {
						onModal = function(_modal: string) end,
						onNotify = function(_id: string, _key: string, _tone: string) end,
					})
					for _, binding in touchBindings do
						local candidate = screen:FindFirstChild(binding.physical, true)
						Support.expect(
							candidate ~= nil and candidate:IsA("TextButton"),
							`{viewport.id}:{binding.physical}:mount`
						)
						if candidate ~= nil and candidate:IsA("TextButton") then
							Support.equal(
								candidate.Active,
								true,
								`{viewport.id}:{binding.physical}:active`
							)
							Support.equal(
								candidate.Visible,
								true,
								`{viewport.id}:{binding.physical}:visible`
							)
							if binding.physical == "hud.control.compass" then
								local bounds = report.controls.compass
								Support.equal(
									candidate.Size.X.Offset,
									bounds.width,
									"compass width"
								)
								Support.equal(
									candidate.Size.Y.Offset,
									bounds.height,
									"compass height"
								)
								Support.equal(candidate.Position.X.Offset, bounds.x, "compass x")
								Support.equal(candidate.Position.Y.Offset, bounds.y, "compass y")
							end
						end
						if binding.phase == "Any" then
							Support.equal(
								controller.resolveTouchControl(binding.physical, "Phase1"),
								binding.command,
								`{viewport.id}:{binding.physical}:Phase1 command`
							)
							Support.equal(
								controller.resolveTouchControl(binding.physical, "Phase2"),
								binding.command,
								`{viewport.id}:{binding.physical}:Phase2 command`
							)
						else
							Support.equal(
								controller.resolveTouchControl(binding.physical, binding.phase),
								binding.command,
								`{viewport.id}:{binding.physical}:{binding.phase} command`
							)
						end
					end
					Support.equal(
						controller.resolveTouchControl("hud.control.context", "Phase1"),
						"Phase1Gadget",
						`{viewport.id}:context Phase1 behavior`
					)
					Support.equal(
						controller.resolveTouchControl("hud.control.context", "Phase2"),
						"Phase2Utility",
						`{viewport.id}:context Phase2 behavior`
					)
					for _, connection in connections do
						connection:Disconnect()
					end
					screen:Destroy()
					table.insert(mountedViewports, viewport.id)
				end
			end
			Support.equal(#mountedViewports, 2, "phone/tablet viewport count")
			return {
				stableId = "hud.control.compass",
				command = "Compass",
				mountedViewports = mountedViewports,
				touchBindingCount = #touchBindings,
				actionable = true,
			}
		end,
	},
}
