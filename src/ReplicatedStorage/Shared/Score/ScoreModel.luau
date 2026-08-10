--!strict

local Combat = require(script.Parent.Parent.Config.Combat)

export type Damage = { attackerUserId: number, hpUnits: number, shieldUnits: number, tick: number }
export type Death = {
	victimUserId: number,
	tick: number,
	directDealerUserId: number?,
	lifeStartedTick: number,
	victimThirdPartyDamageUnits: number,
}
export type Resolution = {
	koUserId: number?,
	assistUserId: number?,
	points: number,
	suppressed: boolean,
}
export type PlayerScore = {
	userId: number,
	score: number,
	kos: number,
	effectiveDamageUnits: number,
	deaths: number,
	finalScoreTick: number,
	tieOrder: number,
}

local MINIMUM_UNITS = Combat.Score.MinimumDamage * 10

local function new(seedOrder: { number })
	local players: { [number]: PlayerScore } = {}
	local ledger: { [number]: { Damage } } = {}
	local pairDeaths: { [string]: { number } } = {}
	local frozen = false
	for order, userId in seedOrder do
		players[userId] = {
			userId = userId,
			score = 0,
			kos = 0,
			effectiveDamageUnits = 0,
			deaths = 0,
			finalScoreTick = 0,
			tieOrder = order,
		}
		ledger[userId] = {}
	end

	local function recordDamage(victimUserId: number, damage: Damage): boolean
		if frozen or damage.attackerUserId == victimUserId then
			return false
		end
		local effective = damage.hpUnits + damage.shieldUnits
		if effective <= 0 then
			return false
		end
		local attacker = players[damage.attackerUserId]
		local victimLedger = ledger[victimUserId]
		if attacker == nil or victimLedger == nil then
			return false
		end
		attacker.effectiveDamageUnits += effective
		table.insert(victimLedger, damage)
		return true
	end

	local function candidates(victimUserId: number, tick: number)
		local totals: { [number]: { damage: number, latest: number } } = {}
		local total = 0
		local retained: { Damage } = {}
		for _, entry in ledger[victimUserId] do
			if entry.tick <= tick and entry.tick + Combat.Score.DamageLedgerTicks > tick then
				table.insert(retained, entry)
				local damage = entry.hpUnits + entry.shieldUnits
				total += damage
				local aggregate = totals[entry.attackerUserId]
				if aggregate == nil then
					totals[entry.attackerUserId] = { damage = damage, latest = entry.tick }
				else
					aggregate.damage += damage
					aggregate.latest = math.max(aggregate.latest, entry.tick)
				end
			end
		end
		ledger[victimUserId] = retained
		return totals, total
	end

	local function ordered(
		totals: { [number]: { damage: number, latest: number } },
		ids: { number }
	)
		table.sort(ids, function(left, right)
			local a = totals[left]
			local b = totals[right]
			if a.damage ~= b.damage then
				return a.damage > b.damage
			end
			if a.latest ~= b.latest then
				return a.latest > b.latest
			end
			return left < right
		end)
	end

	local function pairKey(left: number, right: number): string
		return if left < right then `{left}:{right}` else `{right}:{left}`
	end

	local function resolveDeath(death: Death): Resolution
		if frozen or players[death.victimUserId] == nil then
			return { points = 0, suppressed = false }
		end
		local totals, total = candidates(death.victimUserId, death.tick)
		local koThreshold = math.max(MINIMUM_UNITS, total * Combat.Score.KnockoutDamageFraction)
		local assistThreshold = math.max(MINIMUM_UNITS, total * Combat.Score.AssistDamageFraction)
		local qualifying: { number } = {}
		for userId, aggregate in totals do
			if aggregate.damage >= koThreshold then
				table.insert(qualifying, userId)
			end
		end
		ordered(totals, qualifying)
		local koUserId: number? = nil
		if
			death.directDealerUserId ~= nil
			and totals[death.directDealerUserId] ~= nil
			and totals[death.directDealerUserId].damage >= koThreshold
		then
			koUserId = death.directDealerUserId
		elseif qualifying[1] ~= nil then
			koUserId = qualifying[1]
		end
		if koUserId == nil then
			koUserId = death.directDealerUserId
		end
		local assistIds: { number } = {}
		for userId, aggregate in totals do
			if userId ~= koUserId and aggregate.damage >= assistThreshold then
				table.insert(assistIds, userId)
			end
		end
		ordered(totals, assistIds)
		local assistUserId = assistIds[1]
		local thirdPartyQualified = false
		for _, userId in qualifying do
			if userId ~= koUserId then
				thirdPartyQualified = true
			end
		end
		local suppressed = false
		if koUserId ~= nil then
			local key = pairKey(death.victimUserId, koUserId)
			local history = pairDeaths[key] or {}
			local recent: { number } = {}
			for _, priorTick in history do
				if priorTick + Combat.Score.RepeatPairWindowTicks >= death.tick then
					table.insert(recent, priorTick)
				end
			end
			table.insert(recent, death.tick)
			pairDeaths[key] = recent
			suppressed = #recent >= 3
				and death.tick - death.lifeStartedTick < Combat.Score.ShortLifeTicks
				and death.victimThirdPartyDamageUnits < Combat.Score.ThirdPlayerDamage * 10
				and not thirdPartyQualified
		end
		local victim = players[death.victimUserId]
		victim.deaths += 1
		table.clear(ledger[death.victimUserId])
		if suppressed then
			return { points = 0, suppressed = true }
		end
		local points = 0
		if koUserId ~= nil and players[koUserId] ~= nil then
			local ko = players[koUserId]
			ko.score += Combat.Score.KnockoutPoints
			ko.kos += 1
			ko.finalScoreTick = death.tick
			points += Combat.Score.KnockoutPoints
		end
		if assistUserId ~= nil and players[assistUserId] ~= nil then
			local assist = players[assistUserId]
			assist.score += Combat.Score.AssistPoints
			assist.finalScoreTick = death.tick
			points += Combat.Score.AssistPoints
		end
		return {
			koUserId = koUserId,
			assistUserId = assistUserId,
			points = points,
			suppressed = false,
		}
	end

	local function rank(): { PlayerScore }
		local result: { PlayerScore } = {}
		for _, player in players do
			table.insert(result, table.clone(player))
		end
		table.sort(result, function(left, right)
			if left.score ~= right.score then
				return left.score > right.score
			end
			if left.kos ~= right.kos then
				return left.kos > right.kos
			end
			if left.effectiveDamageUnits ~= right.effectiveDamageUnits then
				return left.effectiveDamageUnits > right.effectiveDamageUnits
			end
			if left.deaths ~= right.deaths then
				return left.deaths < right.deaths
			end
			if left.finalScoreTick ~= right.finalScoreTick then
				return left.finalScoreTick < right.finalScoreTick
			end
			return left.tieOrder < right.tieOrder
		end)
		return result
	end

	return table.freeze({
		recordDamage = recordDamage,
		resolveDeath = resolveDeath,
		rank = rank,
		freeze = function()
			frozen = true
		end,
	})
end

return table.freeze({ new = new })
