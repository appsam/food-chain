--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VirtualProfileStore = require(ServerScriptService.Tests.Support.VirtualProfileStore)
local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local RewardService = require(ServerScriptService.Services.RewardService)

type Store = typeof(VirtualProfileStore.new())

local function expectEqual(actual: unknown, expected: unknown, label: string)
	if actual ~= expected then
		error(`{label}: expected={tostring(expected)} actual={tostring(actual)}`)
	end
end

local function expectTrue(value: boolean, label: string)
	if not value then
		error(`{label}: expected=true`)
	end
end

local function makeStore(): (Store, string, string)
	local store = VirtualProfileStore.new()
	local key = "player:1601"
	local ownerToken = "reward-owner"
	store:seed(key, ownerToken, {
		coins = 60,
		namedStock = { SealCharm = 0, ThiefGlove = 0, DecoyOffering = 0, PushPlate = 0 },
		lastCommittedEconomySeq = 0,
	})
	return store, key, ownerToken
end

local function seedActive(service: RewardService.Harness, userId: number, count: number)
	for second = 1, count do
		local result = service:recordActiveSecond(userId, {
			phase = if second % 2 == 0 then "Phase2" else "Phase1",
			serverSecond = second,
			source = if second % 3 == 0 then "ACCEPTED_ACTION" else "SELF_MOVE",
		})
		expectTrue(result.accepted, `active second {second}`)
	end
end

local tests = {
	{
		name = "maximum-reward-and-lineage-deduplication",
		class = "happy",
		run = function(_seed: number): unknown
			local service = RewardService.new()
			local userId = 1601
			service:registerPlayer(userId)
			for index = 1, 10 do
				local acquisition = service:recordCollection(userId, `lineage-{index}`, "NATURAL")
				expectTrue(acquisition.accepted, `natural collection {index}`)
			end
			for index = 11, 12 do
				expectEqual(
					service:recordCollection(userId, `lineage-{index}`, "NATURAL").reason,
					"PICKUP_CAP_REACHED",
					`natural collection cap {index}`
				)
			end
			expectEqual(
				service:recordCollection(userId, "lineage-1", "NATURAL").reason,
				"LINEAGE_ALREADY_COUNTED",
				"natural duplicate"
			)
			for _, kind in ipairs({ "REPLACEMENT", "THEFT", "DECOY", "RECIRCULATION" }) do
				expectEqual(
					service:recordCollection(userId, `other-{kind}`, kind).reason,
					"NON_QUALIFYING_ACQUISITION",
					`{kind} collection`
				)
				expectEqual(
					service:recordCollection(userId, `other-{kind}`, "NATURAL").reason,
					"LINEAGE_ALREADY_DISQUALIFIED",
					`{kind} reacquisition`
				)
			end
			for slot = 1, 2 do
				local equip = service:recordFirstSlotEquip(userId, slot)
				expectTrue(equip.accepted, `first slot {slot}`)
			end
			expectEqual(
				service:recordFirstSlotEquip(userId, 3).reason,
				"ACTIVE_SLOT_NOT_FIRST",
				"replacement slot"
			)
			service:recordEffectiveDamage(userId, 100)
			service:recordCosmeticSink(userId, "altar-emote")
			service:recordCosmeticSink(userId, "altar-emote")
			for _ = 1, 4 do
				service:recordKnockout(userId)
			end
			seedActive(service, userId, 90)
			local result = service:finalizeRound(userId, {
				roundId = 1601,
				rosterSize = 12,
				participation = "FINISHER",
				placement = 1,
				rawAtTransition = 8,
			})
			expectTrue(result.eligible, "maximum eligible")
			expectEqual(result.baseReward, 95, "maximum base reward")
			expectEqual(result.payout, 95, "maximum payout")
			local replay = service:finalizeRound(userId, {
				roundId = 1601,
				rosterSize = 12,
				participation = "FINISHER",
				placement = 1,
				rawAtTransition = 8,
			})
			expectEqual(replay.payout, 95, "replayed payout")
			expectTrue(replay.idempotent, "replayed finalization")
			return {
				baseReward = result.baseReward,
				payout = result.payout,
				collections = result.qualifyingCollections,
				activeSeconds = result.serverObservedActiveSeconds,
				cosmeticSinks = service:getSummary(userId).cosmeticSinks,
			}
		end,
	},
	{
		name = "eligibility-floor-roster-contribution-and-disconnect",
		class = "happy",
		run = function(_seed: number): unknown
			local cases = {}
			local function runCase(
				label: string,
				options: RewardService.FinalizeInput,
				expected: number
			)
				local service = RewardService.new()
				local userId = 1700 + #cases
				service:registerPlayer(userId)
				seedActive(service, userId, 90)
				service:recordEffectiveDamage(userId, options.damageOverride or 25)
				if options.craftOverride ~= false then
					service:recordFirstSlotEquip(userId, 1)
				end
				local merged = table.clone(options)
				merged.roundId = 1700 + #cases
				local result = service:finalizeRound(userId, merged)
				expectEqual(result.payout, expected, label)
				table.insert(
					cases,
					{ label = label, payout = result.payout, eligible = result.eligible }
				)
			end
			runCase("eligible floor", {
				rosterSize = 6,
				participation = "FINISHER",
				placement = 0,
				rawAtTransition = 0,
			}, Economy.Reward.EligibleFloor)
			runCase("small roster", {
				rosterSize = 5,
				participation = "FINISHER",
				placement = 1,
				rawAtTransition = 6,
			}, 0)
			runCase("contribution missing", {
				rosterSize = 8,
				participation = "FINISHER",
				placement = 1,
				rawAtTransition = 6,
				damageOverride = 24,
			}, 0)
			runCase("disconnected", {
				rosterSize = 8,
				participation = "DISCONNECTED",
				placement = 1,
				rawAtTransition = 6,
			}, 0)
			return cases
		end,
	},
	{
		name = "exact-active-second-classification",
		class = "happy",
		run = function(_seed: number): unknown
			local service = RewardService.new()
			local userId = 1801
			service:registerPlayer(userId)
			local accepted = {
				{ phase = "Phase1", serverSecond = 1, source = "SELF_MOVE" },
				{ phase = "Phase1", serverSecond = 2, source = "ACCEPTED_ACTION" },
				{ phase = "Phase2", serverSecond = 3, source = "SELF_MOVE" },
			}
			for _, observation in accepted do
				expectTrue(
					service:recordActiveSecond(userId, observation).accepted,
					"accepted activity"
				)
			end
			local ignored = {
				{ phase = "Waiting", serverSecond = 4, source = "SELF_MOVE" },
				{ phase = "Phase1", serverSecond = 5, source = "FORCED_MOVE" },
				{ phase = "Phase1", serverSecond = 6, source = "CAMERA_ONLY" },
				{ phase = "Phase1", serverSecond = 7, source = "REJECTED_ACTION" },
				{ phase = "Phase2", serverSecond = 8, source = "SHOP" },
				{ phase = "Phase2", serverSecond = 9, source = "LOADING" },
				{ phase = "Phase2", serverSecond = 10, source = "RESPAWN" },
				{ phase = "Phase2", serverSecond = 11, source = "AFK_SUSPENDED" },
			}
			for _, observation in ignored do
				expectEqual(
					service:recordActiveSecond(userId, observation).reason,
					"ACTIVE_SECOND_NOT_QUALIFYING",
					"ignored activity"
				)
			end
			expectEqual(
				service:recordActiveSecond(userId, accepted[1]).reason,
				"ACTIVE_SECOND_ALREADY_COUNTED",
				"same second"
			)
			expectEqual(
				service:getSummary(userId).serverObservedActiveSeconds,
				3,
				"active second count"
			)
			return service:getSummary(userId)
		end,
	},
	{
		name = "afk-phase2-clock-edges-and-score-block",
		class = "failure",
		run = function(_seed: number): unknown
			local service = RewardService.new()
			local userId = 1901
			service:registerPlayer(userId)
			local phaseOne = service:observeAfk(userId, 70, false, "Phase1")
			expectEqual(phaseOne.kind, "NOOP", "phase1 idle")
			service:beginPhase2(userId, 0)
			expectEqual(service:observeAfk(userId, 44.999, false, "Phase2").kind, "NOOP", "44.999")
			expectEqual(service:observeAfk(userId, 45, false, "Phase2").kind, "WARNING", "45.000")
			expectEqual(
				service:observeAfk(userId, 59.999, true, "Phase2").kind,
				"ACTION_RESET",
				"59.999 reset"
			)
			expectEqual(
				service:observeAfk(userId, 104.999, false, "Phase2").kind,
				"WARNING",
				"reset warning"
			)
			local suspended = service:observeAfk(userId, 120, false, "Phase2")
			expectEqual(suspended.kind, "SUSPENDED", "60 second suspend")
			expectEqual(
				service:recordEffectiveDamage(userId, 100).reason,
				"AFK_SUSPENDED",
				"afk damage"
			)
			expectEqual(service:recordKnockout(userId).reason, "AFK_SUSPENDED", "afk ko")
			local returning = service:observeAfk(userId, 120.1, true, "Phase2")
			expectEqual(returning.kind, "RESPAWNING", "return input")
			expectEqual(
				service:observeAfk(userId, 123.599, false, "Phase2").kind,
				"RESPAWNING",
				"early respawn"
			)
			expectEqual(
				service:observeAfk(userId, 123.6, false, "Phase2").kind,
				"RESPAWNED",
				"3.5 second respawn"
			)
			return {
				warningAt = 45,
				suspendedAt = 120,
				respawnAt = 123.6,
			}
		end,
	},
	{
		name = "atomic-coin-purchase-and-replay-rejection",
		class = "failure",
		run = function(_seed: number): unknown
			local store, key, ownerToken = makeStore()
			local service = RewardService.new({
				profileStore = store,
				profileBinding = function(_userId: number)
					return { key = key, ownerToken = ownerToken }
				end,
			})
			service:registerPlayer(2001)
			local first = service:purchaseStock(2001, "ThiefGlove", 1)
			expectTrue(first.ok, "first purchase")
			expectEqual(first.coins, 0, "purchase coins")
			expectEqual(first.stock, 1, "purchase stock")
			local replay = service:purchaseStock(2001, "ThiefGlove", 1)
			expectEqual(replay.reason, "ECONOMY_SEQ_DUPLICATE", "purchase replay")
			local profile = store:read(key)
			if profile == nil then
				error("PROFILE_MISSING_AFTER_PURCHASE")
			end
			expectEqual(profile.profile.coins, 0, "profile coins")
			expectEqual(profile.profile.namedStock.ThiefGlove, 1, "profile stock")
			return { first = first, replay = replay }
		end,
	},
	{
		name = "finalization-write-through-and-counters-once",
		class = "happy",
		run = function(_seed: number): unknown
			local store, key, ownerToken = makeStore()
			local service = RewardService.new({
				profileStore = store,
				profileBinding = function(_userId: number)
					return { key = key, ownerToken = ownerToken }
				end,
			})
			local userId = 2101
			service:registerPlayer(userId)
			seedActive(service, userId, 90)
			service:recordEffectiveDamage(userId, 100)
			local first = service:finalizeRound(userId, {
				roundId = 2101,
				economySeq = 1,
				rosterSize = 6,
				participation = "FINISHER",
				placement = 1,
				rawAtTransition = 0,
			})
			expectTrue(first.settled, "reward settlement")
			expectEqual(first.payout, 45, "settled placement reward")
			local replay = service:finalizeRound(userId, {
				roundId = 2101,
				economySeq = 1,
				rosterSize = 6,
				participation = "FINISHER",
				placement = 1,
				rawAtTransition = 0,
			})
			expectTrue(replay.idempotent, "reward settlement replay")
			local snapshot = store:read(key)
			if snapshot == nil then
				error("PROFILE_MISSING_AFTER_REWARD")
			end
			expectEqual(snapshot.profile.coins, 105, "reward coins")
			expectEqual(snapshot.profile.wins, 1, "wins")
			expectEqual(snapshot.profile.matches, 1, "matches")
			expectEqual(snapshot.profile.placements, 1, "placements")
			expectEqual(snapshot.profile.lastCommittedEconomySeq, 1, "reward seq")
			return {
				payout = first.payout,
				coins = snapshot.profile.coins,
				wins = snapshot.profile.wins,
				matches = snapshot.profile.matches,
				placements = snapshot.profile.placements,
			}
		end,
	},
}

return table.freeze({ name = "rewards", tests = table.freeze(tests) })
