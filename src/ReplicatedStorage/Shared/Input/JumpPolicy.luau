--!strict

local function allowsVoluntary(phase: string): boolean
	return phase == "Phase1"
end

local function apply(phase: string, humanoid: Humanoid, jumpButton: GuiObject?)
	local allowed = allowsVoluntary(phase)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, allowed)
	if jumpButton ~= nil then
		jumpButton.Visible = allowed
	end
end

return table.freeze({
	allowsVoluntary = allowsVoluntary,
	apply = apply,
})
