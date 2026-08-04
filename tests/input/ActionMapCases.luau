--!strict

local Support = require(script.Parent.TestSupport)

type Binding = {
	command: string,
	device: string,
	physical: string,
	phase: string,
}
type ActionMap = {
	Bindings: { Binding },
	validate: (
		{ Binding }?
	) -> {
		ok: boolean,
		bindingCount: number,
		missing: { string },
		duplicates: { string },
	},
	resolve: (string, string, string) -> string?,
}

local expected = {
	Desktop = {
		MoveForward = "W",
		MoveLeft = "A",
		MoveBackward = "S",
		MoveRight = "D",
		Camera = "MouseDelta",
		Attack = "MouseButton1",
		Dash = "LeftShift",
		Active1 = "Q",
		Active2 = "E",
		Interact = "F",
		Phase1Gadget = "G",
		Phase2Utility = "R",
		Compass = "C",
		Inventory = "Tab",
	},
	Gamepad = {
		Move = "Thumbstick1",
		Camera = "Thumbstick2",
		Attack = "ButtonR2",
		Dash = "ButtonB",
		Active1 = "ButtonL1",
		Active2 = "ButtonR1",
		Interact = "ButtonX",
		Phase1Gadget = "DPadDown",
		Phase2Utility = "ButtonY",
		Compass = "DPadUp",
		Inventory = "ButtonSelect",
	},
	Touch = {
		Move = "DynamicThumbstick",
		Camera = "TouchCamera",
		Attack = "hud.control.attack",
		Dash = "hud.control.dash",
		Active1 = "hud.control.activeOne",
		Active2 = "hud.control.activeTwo",
		Interact = "hud.control.interact",
		Phase1Gadget = "hud.control.context",
		Phase2Utility = "hud.control.context",
		Compass = "hud.control.compass",
		Inventory = "hud.control.inventory",
	},
}

local function load(): ActionMap
	local loaded = require(Support.shared({ "Input", "ActionMap" }))
	if
		type(loaded) ~= "table"
		or type(loaded.Bindings) ~= "table"
		or type(loaded.validate) ~= "function"
		or type(loaded.resolve) ~= "function"
	then
		error("TODO6_ACTION_MAP_EXPORT_INVALID")
	end
	local actionMap: ActionMap = loaded
	return actionMap
end

return {
	{
		name = "exact-action-map-table-is-complete",
		class = "happy",
		run = function(_seed: number): unknown
			local map = load()
			local observed = 0
			for device, commands in pairs(expected) do
				for command, physical in pairs(commands) do
					local phase = if command == "Phase1Gadget"
						then "Phase1"
						elseif command == "Phase2Utility" then "Phase2"
						else "Any"
					Support.equal(
						map.resolve(device, physical, phase),
						command,
						`{device}:{command}`
					)
					observed += 1
				end
			end
			local report = map.validate(nil)
			Support.expect(report.ok, table.concat(report.missing, "|"))
			Support.equal(report.bindingCount, observed, "exact binding count")
			return { bindingCount = observed, devices = 3 }
		end,
	},
	{
		name = "duplicate-physical-binding-injection-is-rejected",
		class = "failure",
		run = function(_seed: number): unknown
			local map = load()
			local injected = table.clone(map.Bindings)
			table.insert(injected, {
				command = "Dash",
				device = "Desktop",
				physical = "MouseButton1",
				phase = "Any",
			})
			local report = map.validate(injected)
			Support.equal(report.ok, false, "duplicate status")
			Support.equal(#report.duplicates, 1, "duplicate count")
			return report
		end,
	},
	{
		name = "phase-contextual-touch-binding-scopes-are-disjoint",
		class = "happy",
		run = function(_seed: number): unknown
			local map = load()
			Support.equal(
				map.resolve("Touch", "hud.control.context", "Phase1"),
				"Phase1Gadget",
				"phase one context"
			)
			Support.equal(
				map.resolve("Touch", "hud.control.context", "Phase2"),
				"Phase2Utility",
				"phase two context"
			)
			Support.expect(map.validate(nil).ok, "disjoint scopes flagged as duplicate")
			return { physical = "hud.control.context", scopes = { "Phase1", "Phase2" } }
		end,
	},
}
