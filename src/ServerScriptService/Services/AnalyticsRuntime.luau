--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PlatformAnalytics = game:GetService("AnalyticsService")

local AnalyticsService = require(script.Parent.AnalyticsService)

type Payload = AnalyticsService.Payload

local emitted: { { eventName: string, payload: Payload } } = {}
local service = AnalyticsService.new(function(eventName: string, payload: Payload)
	table.insert(emitted, { eventName = eventName, payload = table.clone(payload) })
	ReplicatedStorage:SetAttribute(
		"FoodChainAnalyticsEmissionCount",
		(ReplicatedStorage:GetAttribute("FoodChainAnalyticsEmissionCount") or 0) + 1
	)
	ReplicatedStorage:SetAttribute("FoodChainAnalyticsLastEvent", eventName)
end)

local AnalyticsRuntime = {}

function AnalyticsRuntime.record(eventName: string, payload: Payload): (boolean, string?)
	return service:record(eventName, payload)
end

function AnalyticsRuntime.recordForPlayer(
	player: Player,
	eventName: string,
	payload: Payload
): (boolean, string?)
	local accepted, diagnostic = service:record(eventName, payload)
	if not accepted then
		return false, diagnostic
	end
	local emittedToPlatform = pcall(function()
		PlatformAnalytics:LogCustomEvent(player, eventName, 1, table.clone(payload))
	end)
	if not emittedToPlatform then
		return false, "ANALYTICS_PLATFORM_UNAVAILABLE"
	end
	return true
end

function AnalyticsRuntime.snapshotForTests(): { { eventName: string, payload: Payload } }
	local copy = {}
	for _, event in emitted do
		table.insert(copy, { eventName = event.eventName, payload = table.clone(event.payload) })
	end
	return copy
end

function AnalyticsRuntime.resetForTests()
	table.clear(emitted)
	ReplicatedStorage:SetAttribute("FoodChainAnalyticsEmissionCount", 0)
	ReplicatedStorage:SetAttribute("FoodChainAnalyticsLastEvent", nil)
end

return table.freeze(AnalyticsRuntime)
