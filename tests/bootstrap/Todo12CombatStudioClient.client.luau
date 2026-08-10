--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StudioTestService = game:GetService("StudioTestService")

local args = StudioTestService:GetTestArgs()
if type(args) ~= "string" or string.sub(args, 1, 7) ~= "todo12:" then
	return
end

local ready = ReplicatedStorage:WaitForChild("FoodChainCombatClientReady") :: RemoteEvent
local start = ReplicatedStorage:WaitForChild("FoodChainCombatStart") :: RemoteEvent
local result = ReplicatedStorage:WaitForChild("FoodChainCombatResult") :: RemoteEvent
local metrics = ReplicatedStorage:WaitForChild("FoodChainCombatMetrics") :: RemoteEvent
local input = ReplicatedStorage:WaitForChild("FoodChainInputIntent") :: RemoteEvent
local player = Players.LocalPlayer
local started = false
local sequence = 0
local activeProfile = ""
local sentAt: { [number]: number } = {}
local latencies: { number } = {}

local function percentile(values: { number }, fraction: number): number
	local ordered = table.clone(values)
	table.sort(ordered)
	local index = math.clamp(math.ceil(#ordered * fraction), 1, #ordered)
	return ordered[index]
end

result.OnClientEvent:Connect(function(payload)
	if type(payload) == "table" and payload.profile == activeProfile then
		local startedAt = sentAt[payload.sequence]
		if startedAt ~= nil then
			table.insert(latencies, (os.clock() - startedAt) * 1000)
			sentAt[payload.sequence] = nil
		end
		player:SetAttribute("Todo12CombatResult", payload.ok == true and "OK" or "FAIL")
		if #latencies == 1000 then
			metrics:FireServer(activeProfile, {
				samples = #latencies,
				ackP95Ms = percentile(latencies, 0.95),
				convergenceP99Ms = percentile(latencies, 0.99),
			})
		end
	end
end)
start.OnClientEvent:Connect(function(profile)
	started = true
	activeProfile = profile
	table.clear(latencies)
	table.clear(sentAt)
	player:SetAttribute("Todo12CombatProfile", profile)
	local configured = pcall(function()
		settings().Network.IncomingReplicationLag = (tonumber(profile) or 0) / 1000
	end)
	player:SetAttribute("Todo12NetworkProfileConfigured", configured)
	task.spawn(function()
		for sample = 1, 1000 do
			sequence += 1
			local yaw = if player.UserId % 2 == 0 then math.pi else 0
			local phase = ReplicatedStorage:GetAttribute("FoodChainPhase")
			local phaseName = if phase == "Phase1" or phase == "Phase2" then phase else "Lobby"
			sentAt[sequence] = os.clock()
			input:FireServer("Attack", "Begin", sequence, sample, yaw, phaseName)
			if sample % 20 == 0 then
				task.wait()
			end
		end
	end)
end)

ready:FireServer(player.UserId)
while not started do
	task.wait()
end
