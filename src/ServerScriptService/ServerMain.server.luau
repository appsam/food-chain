--!strict

local ServerScriptService = game:GetService("ServerScriptService")

type WorldBuilder = { rebuild: () -> Instance }
type InputService = { start: () -> RemoteEvent }

local startupOrder: { string } = {
	"Services",
	"World",
}

local function startBoundary(boundary: string): ()
	if boundary == "Services" then
		local servicesFolder = ServerScriptService:WaitForChild("Services")
		local moduleScript = servicesFolder:WaitForChild("InputService")
		if not moduleScript:IsA("ModuleScript") then
			error("INPUT_SERVICE_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.start) ~= "function" then
			error("INPUT_SERVICE_EXPORT_INVALID")
		end
		local service: InputService = loaded
		service.start()
	elseif boundary == "World" then
		local worldFolder = ServerScriptService:WaitForChild("World")
		local moduleScript = worldFolder:WaitForChild("WorldBuilder")
		if not moduleScript:IsA("ModuleScript") then
			error("WORLD_BUILDER_MODULE_INVALID")
		end
		local loaded = require(moduleScript)
		if type(loaded) ~= "table" or type(loaded.rebuild) ~= "function" then
			error("WORLD_BUILDER_EXPORT_INVALID")
		end
		local builder: WorldBuilder = loaded
		builder.rebuild()
	end
end

for _, boundary in ipairs(startupOrder) do
	startBoundary(boundary)
end
