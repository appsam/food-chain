--!strict

export type Reason = "duplicate-ready" | "extra-ready" | "malformed-ready"

export type Tracker = {
	observe: (playerUserId: number, reportedUserId: any) -> Reason?,
	readyCount: () -> number,
	violation: () -> Reason?,
}

type ContractCase = {
	name: string,
	expectedPlayers: number,
	events: { { playerUserId: number, reportedUserId: any } },
	expectedReason: Reason,
}

local function new(expectedPlayers: number): Tracker
	assert(expectedPlayers > 0, "TASK22_READY_EXPECTED_PLAYERS")
	local readyUserIds: { [number]: boolean } = {}
	local readyCount = 0
	local firstViolation: Reason? = nil

	local function observe(playerUserId: number, reportedUserId: any): Reason?
		if firstViolation ~= nil then
			return firstViolation
		end
		if type(reportedUserId) ~= "number" or reportedUserId ~= playerUserId then
			firstViolation = "malformed-ready"
		elseif readyUserIds[playerUserId] then
			firstViolation = "duplicate-ready"
		elseif readyCount >= expectedPlayers then
			firstViolation = "extra-ready"
		else
			readyUserIds[playerUserId] = true
			readyCount += 1
		end
		return firstViolation
	end

	return table.freeze({
		observe = observe,
		readyCount = function(): number
			return readyCount
		end,
		violation = function(): Reason?
			return firstViolation
		end,
	})
end

local function runContractCases(): { { name: string, passed: boolean, reason: Reason? } }
	local cases: { ContractCase } = {
		{
			name = "post-barrier-duplicate-ready",
			expectedPlayers = 2,
			events = {
				{ playerUserId = 1, reportedUserId = 1 },
				{ playerUserId = 2, reportedUserId = 2 },
				{ playerUserId = 1, reportedUserId = 1 },
			},
			expectedReason = "duplicate-ready",
		},
		{
			name = "post-barrier-extra-ready",
			expectedPlayers = 2,
			events = {
				{ playerUserId = 1, reportedUserId = 1 },
				{ playerUserId = 2, reportedUserId = 2 },
				{ playerUserId = 3, reportedUserId = 3 },
			},
			expectedReason = "extra-ready",
		},
		{
			name = "post-barrier-malformed-ready",
			expectedPlayers = 2,
			events = {
				{ playerUserId = 1, reportedUserId = 1 },
				{ playerUserId = 2, reportedUserId = 2 },
				{ playerUserId = 1, reportedUserId = "not-a-user-id" },
			},
			expectedReason = "malformed-ready",
		},
	}
	local results: { { name: string, passed: boolean, reason: Reason? } } = {}
	for _, case in cases do
		local tracker = new(case.expectedPlayers)
		for _, event in case.events do
			tracker.observe(event.playerUserId, event.reportedUserId)
		end
		local reason = tracker.violation()
		table.insert(results, {
			name = case.name,
			passed = reason == case.expectedReason,
			reason = reason,
		})
	end
	return results
end

return table.freeze({
	new = new,
	runContractCases = runContractCases,
})
