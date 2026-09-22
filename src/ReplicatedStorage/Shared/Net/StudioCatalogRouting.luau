--!strict

export type Route = {
	testName: string,
	players: number,
	prefix: string,
	suite: string,
	mode: "happy" | "failure",
	profiles: { string }?,
}

local function route(
	testName: string,
	players: number,
	prefix: string,
	suite: string,
	mode: "happy" | "failure",
	profiles: { string }?
): Route
	return table.freeze({
		testName = testName,
		players = players,
		prefix = prefix,
		suite = suite,
		mode = mode,
		profiles = if profiles == nil then nil else table.freeze(profiles),
	})
end

local Routes: { Route } = {
	route(
		"studio-shortened-happy-round-traverses-normal-edges-once",
		1,
		"todo23",
		"round",
		"happy",
		nil
	),
	route("studio-forged-intents-and-transition-drop-recover", 1, "todo7", "round", "failure", nil),
	route("studio-six-client-supply-happy", 6, "todo7", "spawn", "happy", nil),
	route("studio-six-client-exhausted-socket-failure", 6, "todo7", "spawn", "failure", nil),
	route("ten-thousand-seed-player-journey-balance", 1, "todo23", "spawn", "happy", nil),
	route(
		"model-atomic-race-and-replacement-drop-regression",
		2,
		"todo23",
		"inventory",
		"happy",
		nil
	),
	route(
		"model-replay-stale-version-and-disconnect-regression",
		2,
		"todo23",
		"inventory",
		"failure",
		nil
	),
	route(
		"studio-two-client-atomic-race-and-replacement-drop",
		2,
		"todo9",
		"inventory",
		"happy",
		nil
	),
	route(
		"studio-replay-stale-version-and-disconnect-failure",
		2,
		"todo9",
		"inventory",
		"failure",
		nil
	),
	route("studio-four-client-production-crafting-boundary", 4, "todo10", "crafting", "happy", nil),
	route(
		"studio-four-client-production-crafting-failure-surfaces",
		4,
		"todo10",
		"crafting",
		"failure",
		nil
	),
	route(
		"studio-six-client-production-gadget-boundary",
		6,
		"todo11",
		"gadget-transactions",
		"happy",
		nil
	),
	route(
		"studio-six-client-production-gadget-failure-boundary",
		6,
		"todo11",
		"gadget-transactions",
		"failure",
		nil
	),
	route(
		"studio-two-client-production-combat-happy",
		2,
		"todo12",
		"combat",
		"happy",
		{ "0", "50", "150" }
	),
	route("studio-two-client-production-combat-failure", 2, "todo12", "combat", "failure", { "0" }),
	route("studio_six_client_match_surface", 6, "todo23", "match", "happy", nil),
	route(
		"production-bridge-all-ten-authoritative-mutations",
		2,
		"todo23",
		"ability_pipeline",
		"happy",
		nil
	),
	route(
		"production-bridge-active-spawn-protection-and-pressure-order",
		2,
		"todo23",
		"ability_pipeline",
		"failure",
		nil
	),
	route(
		"production-bridge-rejection-interruption-death-respawn-round-reset",
		2,
		"todo23",
		"ability_pipeline",
		"failure",
		nil
	),
	route(
		"isolated-harness-teardown-preserves-real-client-production-ingress",
		6,
		"todo14",
		"ability_pipeline",
		"happy",
		nil
	),
	route(
		"fixed-build-duel-ttk-and-dominant-pair-thresholds",
		2,
		"todo23",
		"ability_pipeline",
		"happy",
		nil
	),
	route("production-coupled-twelve-principal-load", 1, "todo23", "adversarial", "happy", nil),
}

local byTestName: { [string]: Route } = {}
for _, descriptor in Routes do
	assert(
		byTestName[descriptor.testName] == nil,
		`duplicate Studio catalog route: {descriptor.testName}`
	)
	byTestName[descriptor.testName] = descriptor
end

local function routeFor(testName: string): Route?
	return byTestName[testName]
end

local function isOneClientCatalogTest(testName: string): boolean
	return routeFor(testName) == nil
end

local function matches(testName: string, prefix: string, suite: string, mode: string): boolean
	local descriptor = routeFor(testName)
	return descriptor ~= nil
		and descriptor.prefix == prefix
		and descriptor.suite == suite
		and descriptor.mode == mode
end

local function matchesLaunch(
	testName: string,
	prefix: string,
	suite: string,
	mode: string,
	players: number
): boolean
	local descriptor = routeFor(testName)
	return matches(testName, prefix, suite, mode)
		and descriptor ~= nil
		and descriptor.players == players
end

return table.freeze({
	Routes = table.freeze(Routes),
	routeFor = routeFor,
	isOneClientCatalogTest = isOneClientCatalogTest,
	matches = matches,
	matchesLaunch = matchesLaunch,
})
