--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RespawnModel = require(ReplicatedStorage.Shared.Score.RespawnModel)
local ScoreModel = require(ReplicatedStorage.Shared.Score.ScoreModel)
local UtilityModel = require(ReplicatedStorage.Shared.Score.UtilityModel)
local CombatService = require(script.Parent.CombatService)
local RoundService = require(script.Parent.RoundService)

type ScoreHarness = typeof(ScoreModel.new({}))
type Runtime = {
	roundDisconnect: () -> (),
	fixedDisconnect: () -> (),
	combatDisconnect: () -> (),
	phase: string,
	frozen: boolean,
	lastFixedTick: number,
	deathHandoffs: number,
	score: ScoreHarness?,
	lifeStartedTicks: { [number]: number },
	respawnDueTicks: { [number]: number },
}

local ScoreService = {}
local activeRuntime: Runtime? = nil

function ScoreService.newHarness(seedOrder: { number })
	return table.freeze({
		respawn = RespawnModel,
		score = ScoreModel.new(seedOrder),
		utility = UtilityModel.new(),
	})
end

function ScoreService.start()
	if activeRuntime ~= nil then
		return
	end
	local phase = "WAITING_FOR_6"
	local frozen = false
	local runtime: Runtime = {
		roundDisconnect = function() end,
		fixedDisconnect = function() end,
		combatDisconnect = function() end,
		phase = phase,
		frozen = frozen,
		lastFixedTick = RoundService.getFixedTick(),
		deathHandoffs = 0,
		score = nil,
		lifeStartedTicks = {},
		respawnDueTicks = {},
	}
	activeRuntime = runtime
	local roundDisconnect = RoundService.observe(function(snapshot)
		phase = snapshot.phase
		frozen = snapshot.phase == "Results" or snapshot.phase == "WAITING_FOR_6"
		if snapshot.phase == "Phase2" and runtime.score == nil then
			runtime.score = ScoreModel.new(snapshot.tieOrder)
			local tick = RoundService.getFixedTick()
			for _, userId in snapshot.activeRosterUserIds do
				runtime.lifeStartedTicks[userId] = tick
			end
		elseif snapshot.phase == "WAITING_FOR_6" then
			runtime.score = nil
			table.clear(runtime.lifeStartedTicks)
			table.clear(runtime.respawnDueTicks)
		elseif snapshot.phase == "Results" and runtime.score ~= nil then
			runtime.score.freeze()
		end
		runtime.phase = phase
		runtime.frozen = frozen
	end)
	local fixedDisconnect = RoundService.observeFixedStep(function(tick)
		if phase == "Phase2" and not frozen then
			runtime.lastFixedTick = tick
			for userId, dueTick in runtime.respawnDueTicks do
				if dueTick <= tick then
					runtime.lifeStartedTicks[userId] = tick
					runtime.respawnDueTicks[userId] = nil
				end
			end
		end
	end)
	local combatDisconnect = CombatService.observeDeathHandoff(function(handoff)
		if phase == "Phase2" and not frozen then
			runtime.deathHandoffs += 1
			local score = runtime.score
			if score ~= nil then
				for _, entry in handoff.ledger do
					score.recordDamage(handoff.victimUserId, {
						attackerUserId = entry.attackerUserId,
						hpUnits = entry.damageUnits,
						shieldUnits = 0,
						tick = entry.tick,
					})
				end
				score.resolveDeath({
					victimUserId = handoff.victimUserId,
					tick = handoff.tick,
					directDealerUserId = if handoff.dealerUserId == 0
						then nil
						else handoff.dealerUserId,
					lifeStartedTick = runtime.lifeStartedTicks[handoff.victimUserId] or 0,
					victimThirdPartyDamageUnits = 0,
				})
				runtime.respawnDueTicks[handoff.victimUserId] = handoff.tick + 210
			end
		end
	end)
	runtime.roundDisconnect = roundDisconnect
	runtime.fixedDisconnect = fixedDisconnect
	runtime.combatDisconnect = combatDisconnect
end

function ScoreService.stop()
	local runtime = activeRuntime
	activeRuntime = nil
	if runtime == nil then
		return
	end
	runtime.roundDisconnect()
	runtime.fixedDisconnect()
	runtime.combatDisconnect()
end

function ScoreService.getDiagnostics()
	local runtime = activeRuntime
	if runtime == nil then
		return nil
	end
	return {
		phase = runtime.phase,
		frozen = runtime.frozen,
		lastFixedTick = runtime.lastFixedTick,
		deathHandoffs = runtime.deathHandoffs,
		ranking = if runtime.score == nil then {} else runtime.score.rank(),
	}
end

return table.freeze(ScoreService)
