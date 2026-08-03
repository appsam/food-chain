--!strict

local ServerScriptService = game:GetService("ServerScriptService")

type WorldBuilder = { rebuild: () -> Instance }

local startupOrder: { string } = {
	"Services",
	"World",
}

local function startBoundary(boundary: string): ()
	if boundary == "World" then
		local worldFolder = ServerScriptService:WaitForChild("World")
		local moduleScript = worldFolder:WaitForChild("WorldBuilder")
		if not moduleScript:IsA("ModuleScript") then
			error("WORLD_BUILDER_MODULE_INVALID")
		end
		local builder = require(moduleScript) :: WorldBuilder
		builder.rebuild()
	end
end

for _, boundary in ipairs(startupOrder) do
	startBoundary(boundary)
end
