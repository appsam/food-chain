--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local AnalyticsService = require(ServerScriptService.Services.AnalyticsService)
local AnalyticsRuntime = require(ServerScriptService.Services.AnalyticsRuntime)

type TestCase = { name: string, class: "happy" | "failure", run: (number) -> unknown }
local tests: { TestCase } = {}

table.insert(tests, {
	name = "bounded-phase-event-reaches-sink",
	class = "happy",
	run = function(_seed)
		local accepted = 0
		local service = AnalyticsService.new(function(_eventName, _payload)
			accepted += 1
		end)
		local ok, diagnostic = service:record("phase_funnel", {
			phase = "Phase1",
			elapsedSeconds = 20,
		})
		assert(ok and diagnostic == nil and accepted == 1, "valid event rejected")
		return "accepted=1"
	end,
})

table.insert(tests, {
	name = "production-runtime-emits-through-privacy-boundary",
	class = "happy",
	run = function(_seed)
		AnalyticsRuntime.resetForTests()
		local ok, diagnostic = AnalyticsRuntime.record("combat_utility", {
			utility = "RushBoots",
			damageBucket = 2,
			outcome = "accepted",
		})
		local events = AnalyticsRuntime.snapshotForTests()
		assert(
			ok and diagnostic == nil and #events == 1 and events[1].eventName == "combat_utility",
			"production runtime did not emit"
		)
		return "runtimeEmissions=1"
	end,
})

table.insert(tests, {
	name = "pii-like-field-is-rejected-before-sink",
	class = "failure",
	run = function(_seed)
		local accepted = 0
		local service = AnalyticsService.new(function(_eventName, _payload)
			accepted += 1
		end)
		local ok, diagnostic = service:record("purchase_flow", {
			gadget = "SealCharm",
			stage = "result",
			outcome = "accepted",
			receiptSecret = "forbidden",
		})
		assert(
			not ok and diagnostic == "ANALYTICS_PII_FIELD:receiptSecret" and accepted == 0,
			"PII field reached sink"
		)
		return diagnostic
	end,
})

table.insert(tests, {
	name = "unknown-field-is-rejected-before-sink",
	class = "failure",
	run = function(_seed)
		local service = AnalyticsService.new(function(_eventName, _payload) end)
		local ok, diagnostic = service:record("retention_proxy", {
			completedRoundsBucket = 2,
			returnedNextRound = true,
			freeForm = "unbounded",
		})
		assert(
			not ok and diagnostic == "ANALYTICS_UNKNOWN_FIELD:retention_proxy.freeForm",
			"unknown field accepted"
		)
		return diagnostic
	end,
})

table.insert(tests, {
	name = "unbounded-category-is-rejected",
	class = "failure",
	run = function(_seed)
		local service = AnalyticsService.new(function(_eventName, _payload) end)
		local ok, diagnostic =
			service:record("error", { code = "raw-stack-trace", phase = "Phase2" })
		assert(
			not ok and diagnostic == "ANALYTICS_CARDINALITY:error.code",
			"unbounded error category accepted"
		)
		return diagnostic
	end,
})

return table.freeze({ name = "analytics", tests = tests })
