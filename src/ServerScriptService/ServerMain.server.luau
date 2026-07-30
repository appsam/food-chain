--!strict

local startupOrder: { string } = {
	"Services",
	"World",
}

local function startBoundary(_boundary: string): ()
	-- Todo 2 establishes the composition boundary; feature services arrive in later todos.
end

for _, boundary in ipairs(startupOrder) do
	startBoundary(boundary)
end
