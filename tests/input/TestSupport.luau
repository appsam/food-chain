--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterGui = game:GetService("StarterGui")
local StarterPlayer = game:GetService("StarterPlayer")

local Support = {}

function Support.expect(condition: boolean, label: string)
	if not condition then
		error(label)
	end
end

function Support.equal(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

function Support.moduleAt(root: Instance, path: { string }): ModuleScript
	local current: Instance? = root
	for _, name in path do
		current = if current == nil then nil else current:FindFirstChild(name)
	end
	if current == nil or not current:IsA("ModuleScript") then
		error(`TODO6_BEHAVIOR_MISSING:{table.concat(path, ".")}`)
	end
	return current
end

function Support.shared(path: { string }): ModuleScript
	return Support.moduleAt(ReplicatedStorage, { "Shared", table.unpack(path) })
end

function Support.controller(name: string): ModuleScript
	return Support.moduleAt(StarterPlayer, {
		"StarterPlayerScripts",
		"Controllers",
		name,
	})
end

function Support.service(name: string): ModuleScript
	return Support.moduleAt(ServerScriptService, { "Services", name })
end

function Support.layout(): ModuleScript
	return Support.moduleAt(StarterGui, { "App", "Layout" })
end

return table.freeze(Support)
