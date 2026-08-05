--!strict

local Journey = require(script.Parent.SpawnJourneySimulation)
local Fixtures = require(script.Parent.SpawnFixtures)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Items = require(ReplicatedStorage.Shared.Config.Items)
local PlayerJourney = require(ReplicatedStorage.Shared.Config.PlayerJourney)
local RoundConfig = require(ReplicatedStorage.Shared.Config.Round)

local SEED_START = 1
local SEED_END = 10000
local PLAYER_SCENARIOS = { 6, 8, 12 }
local ONE_COMBO_DEADLINE = 120

local function percentile(sorted: { number }, fraction: number): number
	local index = math.clamp(math.ceil(#sorted * fraction), 1, #sorted)
	return sorted[index]
end

local function wilson(successes: number, samples: number): { lower: number, upper: number }
	local z = 1.959963984540054
	local proportion = successes / samples
	local denominator = 1 + z * z / samples
	local center = (proportion + z * z / (2 * samples)) / denominator
	local margin = z
		* math.sqrt((proportion * (1 - proportion) + z * z / (4 * samples)) / samples)
		/ denominator
	return { lower = center - margin, upper = center + margin }
end

local function completionScore(result: Journey.Result): number
	local score = 0
	for _, player in result.players do
		score += player.completed
	end
	return score
end

local tests = {
	{
		name = "altar-admission-is-face-busy-without-future-reservation",
		class = "failure",
		run = function(seed: number): unknown
			local openTick = RoundConfig.Ticks.Phase1Opening
			local farFutureTick = openTick + RoundConfig.Ticks.Phase1Main
			local blocked = Journey.probeAltarAdmissions({
				seed = seed,
				faceCount = 1,
				initialBusyUntilTick = farFutureTick,
				attempts = { { userId = 101, atTick = openTick } },
			})
			Fixtures.equal(blocked.attempts[1].reason, "FACE_BUSY", "busy face rejects immediately")
			Fixtures.equal(blocked.craftStarts, 0, "busy face creates no future craft")
			Fixtures.equal(blocked.futureReservations, 0, "busy face creates no reservation")

			local releaseTick = openTick + PlayerJourney.Altar.ChannelTicks
			local retried = Journey.probeAltarAdmissions({
				seed = seed,
				faceCount = 1,
				initialBusyUntilTick = releaseTick,
				attempts = {
					{ userId = 101, atTick = openTick },
					{ userId = 101, atTick = releaseTick },
				},
			})
			Fixtures.equal(
				retried.attempts[1].reason,
				"FACE_BUSY",
				"first explicit attempt is busy"
			)
			Fixtures.equal(retried.attempts[2].reason, "STARTED", "later explicit retry starts")
			Fixtures.equal(retried.craftStarts, 1, "explicit retry creates one craft")

			local ascending = Journey.probeAltarAdmissions({
				seed = seed,
				faceCount = 1,
				tieOrderUserIds = { 101, 202 },
				attempts = {
					{ userId = 101, atTick = openTick },
					{ userId = 202, atTick = openTick },
				},
			})
			local descending = Journey.probeAltarAdmissions({
				seed = seed,
				faceCount = 1,
				tieOrderUserIds = { 202, 101 },
				attempts = {
					{ userId = 101, atTick = openTick },
					{ userId = 202, atTick = openTick },
				},
			})
			Fixtures.expect(
				ascending.winners[1] ~= descending.winners[1],
				"tie order changes winner"
			)
			Fixtures.equal(
				ascending.craftStarts,
				descending.craftStarts,
				"tie order preserves capacity"
			)
			return {
				blocked = blocked,
				retried = retried,
				ascending = ascending,
				descending = descending,
			}
		end,
	},
	{
		name = "journey-model-sanity-distinguishes-claims-travel-crafting-and-contention",
		class = "failure",
		run = function(seed: number): unknown
			local baseline = Journey.run({ seed = seed, playerCount = 12 })
			local slower = Journey.run({
				seed = seed,
				playerCount = 12,
				altarDetour = true,
				craftChannelTicks = PlayerJourney.Altar.ChannelTicks
					+ RoundConfig.Ticks.Phase1Opening,
			})
			local contested = Journey.run({ seed = seed, playerCount = 12, altarFaceCount = 1 })
			local zeroCraft = Journey.run({
				seed = seed,
				playerCount = 12,
				craftOpenTick = RoundConfig.Ticks.Phase1Opening
					+ RoundConfig.Ticks.Phase1Main
					+ RoundConfig.Ticks.Phase1Frenzy,
			})
			local noAltar = Journey.run({ seed = seed, playerCount = 12, allowAltar = false })
			Fixtures.expect(
				completionScore(slower) < completionScore(baseline),
				"travel/channel increase declines completion"
			)
			Fixtures.expect(
				completionScore(contested) <= completionScore(baseline),
				"contention never improves completion"
			)
			Fixtures.equal(baseline.futureReservations, 0, "baseline has no future reservations")
			Fixtures.expect(contested.faceBusyRejections > 0, "one-face contention emits FACE_BUSY")
			Fixtures.expect(
				contested.explicitAltarRetryEvents >= contested.faceBusyRejections,
				"every FACE_BUSY has an explicit retry event"
			)
			Fixtures.equal(
				completionScore(zeroCraft),
				0,
				"zero craft opportunity completes nothing"
			)
			Fixtures.equal(completionScore(noAltar), 0, "raw claims without altar complete nothing")
			local rawClaims = 0
			for _, player in noAltar.players do
				rawClaims += player.rawClaims
				Fixtures.equal(player.altarVisits, 0, "no-altar policy has no altar visit")
			end
			Fixtures.expect(rawClaims > 0, "no-altar policy still obtains raw claims")
			return {
				baselineCompleted = completionScore(baseline),
				slowerCompleted = completionScore(slower),
				contestedCompleted = completionScore(contested),
				zeroCraftCompleted = completionScore(zeroCraft),
				noAltarCompleted = completionScore(noAltar),
				noAltarRawClaims = rawClaims,
			}
		end,
	},
	{
		name = "ten-thousand-seed-player-journey-balance",
		class = "happy",
		run = function(_seed: number): unknown
			local startedAt = os.clock()
			local oneBy120 = 0
			local twoByTransition = 0
			local playerSamples = 0
			local suppliedSeeds = 0
			local contentionLosses = 0
			local faceBusyRejections = 0
			local explicitAltarRetryEvents = 0
			local faceBusyRetryTravelSeconds = 0
			local powerSamples: { number } = {}
			local scenarioSamples: { [number]: number } = {}
			local scenarioOne: { [number]: number } = {}
			local scenarioTwo: { [number]: number } = {}
			for seed = SEED_START, SEED_END do
				local playerCount = PLAYER_SCENARIOS[((seed - SEED_START) % #PLAYER_SCENARIOS) + 1]
				local result = Journey.run({ seed = seed, playerCount = playerCount })
				if result.everyTypeSupplied then
					suppliedSeeds += 1
				end
				contentionLosses += result.claimContentionLosses
				faceBusyRejections += result.faceBusyRejections
				explicitAltarRetryEvents += result.explicitAltarRetryEvents
				faceBusyRetryTravelSeconds += result.faceBusyRetryTravelSeconds
				Fixtures.equal(
					result.futureReservations,
					0,
					"journey seed has no future reservations"
				)
				for _, player in result.players do
					playerSamples += 1
					scenarioSamples[playerCount] = (scenarioSamples[playerCount] or 0) + 1
					if player.oneAt ~= nil and player.oneAt <= ONE_COMBO_DEADLINE then
						oneBy120 += 1
						scenarioOne[playerCount] = (scenarioOne[playerCount] or 0) + 1
					end
					if player.twoAt ~= nil and player.twoAt <= result.transitionAt then
						twoByTransition += 1
						scenarioTwo[playerCount] = (scenarioTwo[playerCount] or 0) + 1
					end
					table.insert(powerSamples, player.completed / 2)
				end
				if seed % 100 == 0 then
					task.wait()
				end
			end
			table.sort(powerSamples)
			local oneRate = oneBy120 / playerSamples
			local twoRate = twoByTransition / playerSamples
			local p10 = percentile(powerSamples, 0.10)
			local p90 = percentile(powerSamples, 0.90)
			Fixtures.expect(p90 > 0, "nonzero journey combat-power denominator")
			local powerGap = (p90 - p10) / p90
			Fixtures.equal(
				suppliedSeeds,
				SEED_END - SEED_START + 1,
				"every journey seed supplies every type"
			)
			Fixtures.expect(oneRate >= 0.90, "journey one combo by 120 threshold")
			Fixtures.expect(twoRate >= 0.80, "journey two combos by transition threshold")
			Fixtures.expect(powerGap <= 0.15, "journey p90 p10 resource RNG power gap")

			local scenarios = {}
			local worstOneRate = math.huge
			local worstTwoRate = math.huge
			local worstScenario = 0
			for _, playerCount in PLAYER_SCENARIOS do
				local samples = scenarioSamples[playerCount]
				local scenarioOneRate = scenarioOne[playerCount] / samples
				local scenarioTwoRate = scenarioTwo[playerCount] / samples
				table.insert(scenarios, {
					playerCount = playerCount,
					playerSamples = samples,
					oneComboBy120Rate = scenarioOneRate,
					twoCombosByTransitionRate = scenarioTwoRate,
				})
				if
					scenarioTwoRate < worstTwoRate
					or (scenarioTwoRate == worstTwoRate and scenarioOneRate < worstOneRate)
				then
					worstOneRate = scenarioOneRate
					worstTwoRate = scenarioTwoRate
					worstScenario = playerCount
				end
			end

			return {
				seedRange = { first = SEED_START, last = SEED_END, count = 10000 },
				rosterScenarios = scenarios,
				methodology = "One shared production SpawnModel per seed uses the real 72 authored sockets, four sectors, altar center/faces, ten ingredients, and ten recipes. Deterministic bots begin at the authored altar center, follow seeded recipe plans, traverse direct Euclidean authored geometry at the locked walk speed, atomically contend for the same pickup generations, hold at most the locked six unstacked raw ingredients, and return to a currently free authored altar face. A busy face returns FACE_BUSY immediately; the bot receives no release time, leaves toward another authored face or the altar center, and retries only on that explicit geometry-derived arrival event. Pickup claims add zero elapsed interaction time. A recipe completes only after the locked opening and 150-tick channel. No premium gadgets are modeled.",
				contentionPolicy = "Global event order is event time then a deterministic seed-shuffled roster rank, then UserId. Pickup claims use the shared SpawnModel, so the first atomic claimant owns the generation. Altar admission checks only live face state at each arrival: currently free alternatives are approached without reservation; all-busy returns FACE_BUSY and triggers a geometry-derived reposition/retry event with no queue or future-release knowledge.",
				conservativeAssumptions = {
					travelDistance = "direct authored Euclidean geometry; no multiplier",
					claimInteractionSeconds = PlayerJourney.Collection.PickupClaimTicks
						/ RoundConfig.TicksPerSecond,
					walkSpeed = PlayerJourney.Movement.WalkSpeedStudsPerSecond,
					bagSlots = Items.BagSlots,
					craftChannelTicks = PlayerJourney.Altar.ChannelTicks,
					craftCloseTick = RoundConfig.Ticks.Phase1Opening
						+ RoundConfig.Ticks.Phase1Main
						+ RoundConfig.Ticks.Phase1Frenzy
						- PlayerJourney.Altar.StartLockBeforeTransitionTicks,
				},
				constantProvenance = {
					{
						modelField = "tickRate",
						configField = "Round.TicksPerSecond",
						source = "src/ReplicatedStorage/Shared/Config/Round.luau:23",
						value = tostring(RoundConfig.TicksPerSecond),
					},
					{
						modelField = "pickupClaimTime",
						configField = "PlayerJourney.Collection.PickupClaimTicks",
						source = "src/ReplicatedStorage/Shared/Config/PlayerJourney.luau:8",
						value = tostring(PlayerJourney.Collection.PickupClaimTicks),
					},
					{
						modelField = "walkSpeed",
						configField = "PlayerJourney.Movement.WalkSpeedStudsPerSecond",
						source = "src/ReplicatedStorage/Shared/Config/PlayerJourney.luau:4",
						value = tostring(PlayerJourney.Movement.WalkSpeedStudsPerSecond),
					},
					{
						modelField = "bagCapacity",
						configField = "Items.BagSlots",
						source = "src/ReplicatedStorage/Shared/Config/Items.luau:25",
						value = tostring(Items.BagSlots),
					},
					{
						modelField = "craftChannel",
						configField = "PlayerJourney.Altar.ChannelTicks",
						source = "src/ReplicatedStorage/Shared/Config/PlayerJourney.luau:12",
						value = tostring(PlayerJourney.Altar.ChannelTicks),
					},
					{
						modelField = "craftStartLock",
						configField = "PlayerJourney.Altar.StartLockBeforeTransitionTicks",
						source = "src/ReplicatedStorage/Shared/Config/PlayerJourney.luau:13",
						value = tostring(PlayerJourney.Altar.StartLockBeforeTransitionTicks),
					},
					{
						modelField = "supplyObservation",
						configField = "Items.Spawn.ExhaustedRetryTicks",
						source = "src/ReplicatedStorage/Shared/Config/Items.luau:35",
						value = tostring(Items.Spawn.ExhaustedRetryTicks),
					},
					{
						modelField = "phaseDurations",
						configField = "Round.Ticks.Phase1Opening/Main/Frenzy",
						source = "src/ReplicatedStorage/Shared/Config/Round.luau:39",
						value = `{RoundConfig.Ticks.Phase1Opening}/{RoundConfig.Ticks.Phase1Main}/{RoundConfig.Ticks.Phase1Frenzy}`,
					},
					{
						modelField = "spawnGeometry",
						configField = "WorldConfig.Sectors/Faces/SocketOffsets/Altar",
						source = "src/ServerScriptService/World/WorldConfig.luau:20,67,74,112",
						value = "4 sectors; 72 sockets; 4 faces; radius 28",
					},
					{
						modelField = "ingredientTypes",
						configField = "Items.IngredientIds",
						source = "src/ReplicatedStorage/Shared/Config/Items.luau:3",
						value = "10",
					},
					{
						modelField = "recipes",
						configField = "Recipes.Catalog",
						source = "src/ReplicatedStorage/Shared/Config/Recipes.luau:27",
						value = "10",
					},
					{
						modelField = "altarNoQueuePolicy",
						configField = "PlayerEconomyContract.AltarFaces",
						source = ".omo/drafts/roblox-food-chain-player-economy-contract.ko.md:153,349",
						value = "4 faces; 1 craft each; FACE_BUSY; no queue; player retry",
					},
					{
						modelField = "balanceThresholds",
						configField = "Todo8.Acceptance",
						source = ".omo/plans/roblox-food-chain.md:225",
						value = "10000;0.90@120s;0.80@transition;0.15",
					},
				},
				thresholds = {
					oneComboBy120Minimum = 0.90,
					twoCombosByTransitionMinimum = 0.80,
					p90P10PowerGapMaximum = 0.15,
				},
				observed = {
					playerSamples = playerSamples,
					typeFloorSeeds = suppliedSeeds,
					oneComboBy120 = oneBy120,
					oneComboBy120Rate = oneRate,
					oneComboBy120Wilson95 = wilson(oneBy120, playerSamples),
					twoCombosByTransition = twoByTransition,
					twoCombosByTransitionRate = twoRate,
					twoCombosByTransitionWilson95 = wilson(twoByTransition, playerSamples),
					combatPowerP10 = p10,
					combatPowerP90 = p90,
					p90P10PowerGap = powerGap,
					claimContentionLosses = contentionLosses,
					faceBusyRejections = faceBusyRejections,
					explicitAltarRetryEvents = explicitAltarRetryEvents,
					futureReservations = 0,
					faceBusyRetryTravelSeconds = faceBusyRetryTravelSeconds,
					worstScenario = worstScenario,
					worstScenarioOneRate = worstOneRate,
					worstScenarioTwoRate = worstTwoRate,
				},
				production = {
					ingredientTypes = 10,
					recipes = 10,
					authoredSockets = 72,
					altarFaces = 4,
					transitionAtSeconds = 210,
				},
				elapsedSeconds = os.clock() - startedAt,
			}
		end,
	},
}

return table.freeze(tests)
