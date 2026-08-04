--!strict

export type Device = "Desktop" | "Gamepad" | "Touch"
export type BindingPhase = "Any" | "Phase1" | "Phase2"
export type Command =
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
export type Binding = {
	command: Command,
	device: Device,
	physical: string,
	phase: BindingPhase,
}
export type ValidationReport = {
	ok: boolean,
	bindingCount: number,
	missing: { string },
	duplicates: { string },
}

local Bindings: { Binding } = {
	{ command = "MoveForward", device = "Desktop", physical = "W", phase = "Any" },
	{ command = "MoveLeft", device = "Desktop", physical = "A", phase = "Any" },
	{ command = "MoveBackward", device = "Desktop", physical = "S", phase = "Any" },
	{ command = "MoveRight", device = "Desktop", physical = "D", phase = "Any" },
	{ command = "Camera", device = "Desktop", physical = "MouseDelta", phase = "Any" },
	{ command = "Attack", device = "Desktop", physical = "MouseButton1", phase = "Any" },
	{ command = "Dash", device = "Desktop", physical = "LeftShift", phase = "Any" },
	{ command = "Active1", device = "Desktop", physical = "Q", phase = "Any" },
	{ command = "Active2", device = "Desktop", physical = "E", phase = "Any" },
	{ command = "Interact", device = "Desktop", physical = "F", phase = "Any" },
	{ command = "Phase1Gadget", device = "Desktop", physical = "G", phase = "Phase1" },
	{ command = "Phase2Utility", device = "Desktop", physical = "R", phase = "Phase2" },
	{ command = "Compass", device = "Desktop", physical = "C", phase = "Any" },
	{ command = "Inventory", device = "Desktop", physical = "Tab", phase = "Any" },
	{ command = "Move", device = "Gamepad", physical = "Thumbstick1", phase = "Any" },
	{ command = "Camera", device = "Gamepad", physical = "Thumbstick2", phase = "Any" },
	{ command = "Attack", device = "Gamepad", physical = "ButtonR2", phase = "Any" },
	{ command = "Dash", device = "Gamepad", physical = "ButtonB", phase = "Any" },
	{ command = "Active1", device = "Gamepad", physical = "ButtonL1", phase = "Any" },
	{ command = "Active2", device = "Gamepad", physical = "ButtonR1", phase = "Any" },
	{ command = "Interact", device = "Gamepad", physical = "ButtonX", phase = "Any" },
	{ command = "Phase1Gadget", device = "Gamepad", physical = "DPadDown", phase = "Phase1" },
	{ command = "Phase2Utility", device = "Gamepad", physical = "ButtonY", phase = "Phase2" },
	{ command = "Compass", device = "Gamepad", physical = "DPadUp", phase = "Any" },
	{ command = "Inventory", device = "Gamepad", physical = "ButtonSelect", phase = "Any" },
	{ command = "Move", device = "Touch", physical = "DynamicThumbstick", phase = "Any" },
	{ command = "Camera", device = "Touch", physical = "TouchCamera", phase = "Any" },
	{ command = "Attack", device = "Touch", physical = "hud.control.attack", phase = "Any" },
	{ command = "Dash", device = "Touch", physical = "hud.control.dash", phase = "Any" },
	{ command = "Active1", device = "Touch", physical = "hud.control.activeOne", phase = "Any" },
	{ command = "Active2", device = "Touch", physical = "hud.control.activeTwo", phase = "Any" },
	{ command = "Interact", device = "Touch", physical = "hud.control.interact", phase = "Any" },
	{
		command = "Phase1Gadget",
		device = "Touch",
		physical = "hud.control.context",
		phase = "Phase1",
	},
	{
		command = "Phase2Utility",
		device = "Touch",
		physical = "hud.control.context",
		phase = "Phase2",
	},
	{ command = "Compass", device = "Touch", physical = "hud.control.compass", phase = "Any" },
	{ command = "Inventory", device = "Touch", physical = "hud.control.inventory", phase = "Any" },
}

local function identity(binding: Binding): string
	return `{binding.device}:{binding.physical}:{binding.phase}:{binding.command}`
end

local function scopesOverlap(first: BindingPhase, second: BindingPhase): boolean
	return first == "Any" or second == "Any" or first == second
end

local function validate(candidate: { Binding }?): ValidationReport
	local selected = candidate or Bindings
	local present: { [string]: boolean } = {}
	local missing: { string } = {}
	local duplicates: { string } = {}
	for index, binding in ipairs(selected) do
		present[identity(binding)] = true
		for earlier = 1, index - 1 do
			local previous = selected[earlier]
			if
				previous.device == binding.device
				and previous.physical == binding.physical
				and scopesOverlap(previous.phase, binding.phase)
			then
				table.insert(duplicates, `{binding.device}:{binding.physical}`)
			end
		end
	end
	for _, binding in ipairs(Bindings) do
		local key = identity(binding)
		if not present[key] then
			table.insert(missing, key)
		end
	end
	return {
		ok = #missing == 0 and #duplicates == 0,
		bindingCount = #selected,
		missing = missing,
		duplicates = duplicates,
	}
end

local function resolve(device: string, physical: string, phase: string): Command?
	for _, binding in ipairs(Bindings) do
		if
			binding.device == device
			and binding.physical == physical
			and (binding.phase == "Any" or binding.phase == phase)
		then
			return binding.command
		end
	end
	return nil
end

return table.freeze({
	Bindings = table.freeze(Bindings),
	validate = validate,
	resolve = resolve,
})
