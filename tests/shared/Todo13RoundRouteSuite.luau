--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Todo13RoundRoute = require(ReplicatedStorage.Shared.Net.Todo13RoundRoute)

type Binding = Todo13RoundRoute.Binding

local commit = "0123456789abcdef0123456789abcdef01234567"
local tree = "89abcdef0123456789abcdef0123456789abcdef"
local placeSha = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
local placeBytes = 1065450

local function binding(): Binding
	return {
		schemaVersion = 2,
		projectName = "FoodChain",
		sourcesClean = true,
		commitSha = commit,
		treeSha = tree,
	}
end

local function route(
	currentCommit: string,
	currentTree: string,
	currentSha: string,
	currentBytes: string,
	mode: string?,
	testName: string?
): string
	local selectedMode = mode or "failure"
	local selectedTest = testName or "studio-forged-intents-and-transition-drop-recover"
	return table.concat({
		"todo13",
		"round",
		selectedMode,
		"41004",
		selectedTest,
		currentCommit,
		currentTree,
		currentSha,
		currentBytes,
		table.concat({ currentCommit, currentTree, currentSha, currentBytes }, "."),
	}, ":")
end

local function expect(value: boolean, label: string)
	if not value then
		error(`TODO13_ROUTE_EXPECTED: {label}`)
	end
end

local function expectRejected(value: boolean, label: string)
	if value then
		error(`TODO13_ROUTE_UNEXPECTED_ACCEPT: {label}`)
	end
end

local tests = {
	{
		name = "valid exact 10-field route",
		class = "happy",
		run = function(_seed: number): unknown
			expect(
				Todo13RoundRoute.parse(
					route(commit, tree, placeSha, tostring(placeBytes)),
					binding()
				),
				"valid"
			)
			return { accepted = true, fields = 10 }
		end,
	},
	{
		name = "9-field route",
		class = "failure",
		run = function(_seed: number): unknown
			local valid = route(commit, tree, placeSha, tostring(placeBytes))
			local fields = string.split(valid, ":")
			table.remove(fields, 10)
			expectRejected(Todo13RoundRoute.parse(table.concat(fields, ":"), binding()), "9 fields")
			return { rejected = true }
		end,
	},
	{
		name = "11-field route",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(
					route(commit, tree, placeSha, tostring(placeBytes)) .. ":extra",
					binding()
				),
				"11 fields"
			)
			return { rejected = true }
		end,
	},
	{
		name = "wrong mode",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(
					route(commit, tree, placeSha, tostring(placeBytes), "happy"),
					binding()
				),
				"mode"
			)
			return { rejected = true }
		end,
	},
	{
		name = "wrong case",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(
					route(
						commit,
						tree,
						placeSha,
						tostring(placeBytes),
						nil,
						"Studio-Forged-Intents-And-Transition-Drop-Recover"
					),
					binding()
				),
				"case"
			)
			return { rejected = true }
		end,
	},
	{
		name = "malformed commit",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(
					route("g" .. string.sub(commit, 2), tree, placeSha, tostring(placeBytes)),
					binding()
				),
				"commit"
			)
			return { rejected = true }
		end,
	},
	{
		name = "malformed tree",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(
					route(
						"0123456789abcdef0123456789abcdef01234567",
						"g" .. string.sub(tree, 2),
						placeSha,
						tostring(placeBytes)
					),
					binding()
				),
				"tree"
			)
			return { rejected = true }
		end,
	},
	{
		name = "malformed place SHA",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(
					route(commit, tree, "g" .. string.sub(placeSha, 2), tostring(placeBytes)),
					binding()
				),
				"place SHA"
			)
			return { rejected = true }
		end,
	},
	{
		name = "zero bytes",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(route(commit, tree, placeSha, "0"), binding()),
				"zero bytes"
			)
			return { rejected = true }
		end,
	},
	{
		name = "negative bytes",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(route(commit, tree, placeSha, "-1"), binding()),
				"negative bytes"
			)
			return { rejected = true }
		end,
	},
	{
		name = "fractional bytes",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(route(commit, tree, placeSha, "1.5"), binding()),
				"fractional bytes"
			)
			return { rejected = true }
		end,
	},
	{
		name = "nonnumeric bytes",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(route(commit, tree, placeSha, "bytes"), binding()),
				"nonnumeric bytes"
			)
			return { rejected = true }
		end,
	},
	{
		name = "wrong attestation",
		class = "failure",
		run = function(_seed: number): unknown
			local valid = route(commit, tree, placeSha, tostring(placeBytes))
			expectRejected(
				Todo13RoundRoute.parse(string.sub(valid, 1, #valid - 1) .. "9", binding()),
				"attestation"
			)
			return { rejected = true }
		end,
	},
	{
		name = "stale commit",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(route(commit, tree, placeSha, tostring(placeBytes)), {
					schemaVersion = 2,
					projectName = "FoodChain",
					sourcesClean = true,
					commitSha = "fedcba9876543210fedcba9876543210fedcba98",
					treeSha = tree,
				}),
				"binding commit mismatch"
			)
			return { rejected = true }
		end,
	},
	{
		name = "stale tree",
		class = "failure",
		run = function(_seed: number): unknown
			expectRejected(
				Todo13RoundRoute.parse(route(commit, tree, placeSha, tostring(placeBytes)), {
					schemaVersion = 2,
					projectName = "FoodChain",
					sourcesClean = true,
					commitSha = commit,
					treeSha = "fedcba9876543210fedcba9876543210fedcba98",
				}),
				"binding tree mismatch"
			)
			return { rejected = true }
		end,
	},
	{
		name = "invalid binding metadata",
		class = "failure",
		run = function(_seed: number): unknown
			local valid = route(commit, tree, placeSha, tostring(placeBytes))
			for label, candidate in pairs({
				["wrong schema"] = {
					schemaVersion = 1,
					projectName = "FoodChain",
					sourcesClean = true,
					commitSha = commit,
					treeSha = tree,
				},
				["wrong project"] = {
					schemaVersion = 2,
					projectName = "Other",
					sourcesClean = true,
					commitSha = commit,
					treeSha = tree,
				},
				["sources not clean"] = {
					schemaVersion = 2,
					projectName = "FoodChain",
					sourcesClean = false,
					commitSha = commit,
					treeSha = tree,
				},
			}) do
				expectRejected(Todo13RoundRoute.parse(valid, candidate), label)
			end
			return { rejected = 3 }
		end,
	},
}

return table.freeze({ name = "todo13-round-route", tests = table.freeze(tests) })
