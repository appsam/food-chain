--!strict

local Routing = require("../../src/ReplicatedStorage/Shared/Net/StudioCatalogRouting")

local function equal(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local expected = {
	["studio-shortened-happy-round-traverses-normal-edges-once"] = { 1, "todo23", "round", "happy" },
	["studio-forged-intents-and-transition-drop-recover"] = { 1, "todo7", "round", "failure" },
	["studio-six-client-supply-happy"] = { 6, "todo7", "spawn", "happy" },
	["studio-six-client-exhausted-socket-failure"] = { 6, "todo7", "spawn", "failure" },
	["ten-thousand-seed-player-journey-balance"] = { 1, "todo23", "spawn", "happy" },
	["model-atomic-race-and-replacement-drop-regression"] = { 2, "todo23", "inventory", "happy" },
	["model-replay-stale-version-and-disconnect-regression"] = {
		2,
		"todo23",
		"inventory",
		"failure",
	},
	["studio-two-client-atomic-race-and-replacement-drop"] = { 2, "todo9", "inventory", "happy" },
	["studio-replay-stale-version-and-disconnect-failure"] = { 2, "todo9", "inventory", "failure" },
	["studio-four-client-production-crafting-boundary"] = { 4, "todo10", "crafting", "happy" },
	["studio-four-client-production-crafting-failure-surfaces"] = {
		4,
		"todo10",
		"crafting",
		"failure",
	},
	["studio-six-client-production-gadget-boundary"] = {
		6,
		"todo11",
		"gadget-transactions",
		"happy",
	},
	["studio-six-client-production-gadget-failure-boundary"] = {
		6,
		"todo11",
		"gadget-transactions",
		"failure",
	},
	["studio-two-client-production-combat-happy"] = { 2, "todo12", "combat", "happy" },
	["studio-two-client-production-combat-failure"] = { 2, "todo12", "combat", "failure" },
	["studio_six_client_match_surface"] = { 6, "todo23", "match", "happy" },
	["production-bridge-all-ten-authoritative-mutations"] = {
		2,
		"todo23",
		"ability_pipeline",
		"happy",
	},
	["production-bridge-active-spawn-protection-and-pressure-order"] = {
		2,
		"todo23",
		"ability_pipeline",
		"failure",
	},
	["production-bridge-rejection-interruption-death-respawn-round-reset"] = {
		2,
		"todo23",
		"ability_pipeline",
		"failure",
	},
	["isolated-harness-teardown-preserves-real-client-production-ingress"] = {
		6,
		"todo14",
		"ability_pipeline",
		"happy",
	},
	["fixed-build-duel-ttk-and-dominant-pair-thresholds"] = {
		2,
		"todo23",
		"ability_pipeline",
		"happy",
	},
	["production-coupled-twelve-principal-load"] = { 1, "todo23", "adversarial", "happy" },
}

local seen = {}
for _, route in Routing.Routes do
	equal(seen[route.testName], nil, `duplicate route {route.testName}`)
	seen[route.testName] = true
	local wanted = expected[route.testName]
	if wanted == nil then
		error(`unexpected route {route.testName}`)
	end
	equal(route.players, wanted[1], `{route.testName} players`)
	equal(route.prefix, wanted[2], `{route.testName} prefix`)
	equal(route.suite, wanted[3], `{route.testName} suite`)
	equal(route.mode, wanted[4], `{route.testName} mode`)
	equal(
		Routing.isOneClientCatalogTest(route.testName),
		false,
		`{route.testName} excluded from N1 catalog`
	)
	equal(
		Routing.matches(route.testName, route.prefix, route.suite, route.mode),
		true,
		`{route.testName} canonical route`
	)
	equal(
		Routing.matchesLaunch(route.testName, route.prefix, route.suite, route.mode, route.players),
		true,
		`{route.testName} canonical launch`
	)
	equal(
		Routing.matchesLaunch(
			route.testName,
			route.prefix,
			route.suite,
			route.mode,
			route.players + 1
		),
		false,
		`{route.testName} wrong player count`
	)
	equal(
		Routing.matches(
			route.testName,
			if route.prefix == "todo23" then "todo7" else "todo23",
			route.suite,
			route.mode
		),
		false,
		`{route.testName} wrong prefix`
	)
	equal(
		Routing.matches(route.testName, route.prefix, route.suite, "all"),
		false,
		`{route.testName} wrong mode`
	)
end

local expectedCount = 0
for testName in expected do
	expectedCount += 1
	equal(seen[testName], true, `missing route {testName}`)
end
equal(#Routing.Routes, expectedCount, "complete route count")
equal(
	Routing.isOneClientCatalogTest("catalogs-and-recipes-are-strict"),
	true,
	"ordinary catalog test"
)
equal(Routing.routeFor("unknown-case"), nil, "unknown case")
local combatHappy = Routing.routeFor("studio-two-client-production-combat-happy")
local combatFailure = Routing.routeFor("studio-two-client-production-combat-failure")
equal(combatHappy and #combatHappy.profiles, 3, "combat happy profiles")
equal(combatFailure and #combatFailure.profiles, 1, "combat failure profiles")

print(
	"STUDIO_CATALOG_ROUTING_GREEN",
	`routes={expectedCount}`,
	"oneClientSafe=ordinary",
	"wrongRoute=rejected"
)
