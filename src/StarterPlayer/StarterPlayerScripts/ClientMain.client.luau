--!strict

local startupOrder: { string } = {
	"Controllers",
}

local function startBoundary(_boundary: string): ()
	-- Todo 2 establishes the composition boundary; feature controllers arrive in later todos.
end

for _, boundary in ipairs(startupOrder) do
	startBoundary(boundary)
end
