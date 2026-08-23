--!strict

export type Clock = {
	now: (self: Clock) -> number,
	advance: (self: Clock, seconds: number) -> number,
	set: (self: Clock, seconds: number) -> (),
}

export type StoredRecord = { revision: number, value: unknown }
export type SharedState = {
	records: { [string]: StoredRecord },
	outage: boolean,
	throttleCount: number,
	conflictCount: number,
	interruptions: { Interruption },
	responseLosses: { Interruption },
	interleave: Interleave?,
	clockSeconds: number,
}
export type Interruption = { operation: string, reason: string, count: number }
export type Interleave = { operation: string, callback: () -> () }
export type BackendOptions = {
	environment: string?,
	now: number?,
	state: SharedState?,
}
export type Result = {
	ok: boolean,
	reason: string?,
	value: unknown?,
	revision: number?,
}
export type Transform = (current: unknown?, revision: number) -> unknown?
export type Backend = {
	environment: string,
	clock: (self: Backend) -> Clock,
	read: (self: Backend, key: string) -> unknown?,
	readRecord: (self: Backend, key: string) -> StoredRecord?,
	seed: (self: Backend, key: string, value: unknown) -> (),
	updateAsync: (self: Backend, key: string, transform: Transform, operation: string?) -> Result,
	setOutage: (self: Backend, enabled: boolean) -> (),
	throttleNext: (self: Backend, count: number) -> (),
	conflictNext: (self: Backend, count: number) -> (),
	interruptNext: (self: Backend, operation: string, reason: string, count: number?) -> (),
	responseLossNext: (self: Backend, operation: string, count: number?) -> (),
	interleaveNext: (self: Backend, operation: string, callback: () -> ()) -> (),
	server: (self: Backend) -> Backend,
	exportSnapshot: (self: Backend) -> unknown,
}

local BackendModel = {}
BackendModel.__index = BackendModel

local ClockModel = {}
ClockModel.__index = ClockModel

type BackendInternal = {
	environment: string,
	_state: SharedState,
	_clock: Clock,
}
type ClockInternal = { _state: SharedState }

local function backendInternal(self: Backend): BackendInternal
	return (self :: unknown) :: BackendInternal
end

local function clockInternal(self: Clock): ClockInternal
	return (self :: unknown) :: ClockInternal
end

local function deepClone(value: unknown): unknown
	if type(value) ~= "table" then
		return value
	end
	local result: { [unknown]: unknown } = {}
	for key, child in pairs(value :: { [unknown]: unknown }) do
		result[deepClone(key)] = deepClone(child)
	end
	return result
end

local function cloneRecord(record: StoredRecord): StoredRecord
	return { revision = record.revision, value = deepClone(record.value) }
end

function ClockModel.now(self: Clock): number
	return clockInternal(self)._state.clockSeconds
end

function ClockModel.advance(self: Clock, seconds: number): number
	if seconds ~= seconds or seconds < 0 or seconds == math.huge then
		error("CLOCK_ADVANCE_INVALID")
	end
	local state = clockInternal(self)._state
	state.clockSeconds += seconds
	return state.clockSeconds
end

function ClockModel.set(self: Clock, seconds: number)
	if seconds ~= seconds or seconds < 0 or seconds == math.huge then
		error("CLOCK_SET_INVALID")
	end
	clockInternal(self)._state.clockSeconds = seconds
end

local function makeClock(state: SharedState): Clock
	return setmetatable({ _state = state }, ClockModel) :: Clock
end

local function newState(now: number): SharedState
	return {
		records = {},
		outage = false,
		throttleCount = 0,
		conflictCount = 0,
		interruptions = {},
		responseLosses = {},
		interleave = nil,
		clockSeconds = now,
	}
end

function BackendModel.clock(self: Backend): Clock
	return backendInternal(self)._clock
end

function BackendModel.readRecord(self: Backend, key: string): StoredRecord?
	local record = backendInternal(self)._state.records[key]
	return if record == nil then nil else cloneRecord(record)
end

function BackendModel.read(self: Backend, key: string): unknown?
	local record = self:readRecord(key)
	return if record == nil then nil else record.value
end

function BackendModel.seed(self: Backend, key: string, value: unknown)
	local state = backendInternal(self)._state
	if state.records[key] ~= nil then
		error("BACKEND_SEED_DUPLICATE")
	end
	state.records[key] = { revision = 1, value = deepClone(value) }
end

function BackendModel.setOutage(self: Backend, enabled: boolean)
	backendInternal(self)._state.outage = enabled
end

function BackendModel.throttleNext(self: Backend, count: number)
	if count < 0 or count % 1 ~= 0 then
		error("BACKEND_THROTTLE_COUNT_INVALID")
	end
	backendInternal(self)._state.throttleCount = count
end

function BackendModel.conflictNext(self: Backend, count: number)
	if count < 0 or count % 1 ~= 0 then
		error("BACKEND_CONFLICT_COUNT_INVALID")
	end
	backendInternal(self)._state.conflictCount = count
end

function BackendModel.interruptNext(
	self: Backend,
	operation: string,
	reason: string,
	count: number?
)
	local selectedCount = count or 1
	if operation == "" or reason == "" or selectedCount < 1 or selectedCount % 1 ~= 0 then
		error("BACKEND_INTERRUPTION_INVALID")
	end
	table.insert(backendInternal(self)._state.interruptions, {
		operation = operation,
		reason = reason,
		count = selectedCount,
	})
end

function BackendModel.interleaveNext(self: Backend, operation: string, callback: () -> ())
	if operation == "" then
		error("BACKEND_INTERLEAVE_INVALID")
	end
	backendInternal(self)._state.interleave = { operation = operation, callback = callback }
end

function BackendModel.responseLossNext(self: Backend, operation: string, count: number?)
	local selectedCount = count or 1
	if operation == "" or selectedCount < 1 or selectedCount % 1 ~= 0 then
		error("BACKEND_RESPONSE_LOSS_INVALID")
	end
	table.insert(backendInternal(self)._state.responseLosses, {
		operation = operation,
		reason = "BACKEND_TIMEOUT",
		count = selectedCount,
	})
end

local function consumeInterruption(interruptions: { Interruption }, operation: string): string?
	for index, interruption in ipairs(interruptions) do
		if interruption.operation == operation then
			interruption.count -= 1
			local reason = interruption.reason
			if interruption.count == 0 then
				table.remove(interruptions, index)
			end
			return reason
		end
	end
	return nil
end

function BackendModel.updateAsync(
	self: Backend,
	key: string,
	transform: Transform,
	operation: string?
): Result
	if type(key) ~= "string" or key == "" then
		return { ok = false, reason = "KEY_INVALID" }
	end
	local state = backendInternal(self)._state
	if state.outage then
		return { ok = false, reason = "BACKEND_OUTAGE" }
	end
	if state.throttleCount > 0 then
		state.throttleCount -= 1
		return { ok = false, reason = "BACKEND_THROTTLED" }
	end
	if state.conflictCount > 0 then
		state.conflictCount -= 1
		return { ok = false, reason = "BACKEND_CONFLICT" }
	end
	local current = state.records[key]
	local currentValue = if current == nil then nil else deepClone(current.value)
	local currentRevision = if current == nil then 0 else current.revision
	local ok, nextValue = pcall(transform, currentValue, currentRevision)
	if not ok then
		return { ok = false, reason = `TRANSFORM_ERROR:{tostring(nextValue)}` }
	end
	if nextValue == nil then
		return {
			ok = false,
			reason = "TRANSFORM_ABORTED",
			value = currentValue,
			revision = currentRevision,
		}
	end
	local operationName = operation or "update"
	local interleave = state.interleave
	if interleave ~= nil and interleave.operation == operationName then
		state.interleave = nil
		interleave.callback()
		local latest = state.records[key]
		local latestRevision = if latest == nil then 0 else latest.revision
		if latestRevision ~= currentRevision then
			return { ok = false, reason = "BACKEND_CONFLICT" }
		end
	end
	local interrupted = consumeInterruption(state.interruptions, operationName)
	if interrupted ~= nil then
		return { ok = false, reason = interrupted }
	end
	local nextRecord: StoredRecord = {
		revision = currentRevision + 1,
		value = deepClone(nextValue),
	}
	state.records[key] = nextRecord
	local responseLost = consumeInterruption(state.responseLosses, operationName)
	if responseLost ~= nil then
		return { ok = false, reason = responseLost }
	end
	return { ok = true, value = deepClone(nextRecord.value), revision = nextRecord.revision }
end

function BackendModel.server(self: Backend): Backend
	local state = backendInternal(self)._state
	return setmetatable({
		environment = backendInternal(self).environment,
		_state = state,
		_clock = makeClock(state),
	}, BackendModel) :: Backend
end

function BackendModel.exportSnapshot(self: Backend): unknown
	local state = backendInternal(self)._state
	local records: { [string]: StoredRecord } = {}
	for key, record in pairs(state.records) do
		records[key] = cloneRecord(record)
	end
	return {
		schemaVersion = 1,
		environment = backendInternal(self).environment,
		clockSeconds = state.clockSeconds,
		records = records,
	}
end

local LocalAtomicUpdateBackend = {}

function LocalAtomicUpdateBackend.new(options: BackendOptions?): Backend
	local selected = options or {}
	local state = selected.state or newState(selected.now or 0)
	if selected.state ~= nil and selected.now ~= nil then
		state.clockSeconds = selected.now
	end
	return setmetatable({
		environment = selected.environment or "studio",
		_state = state,
		_clock = makeClock(state),
	}, BackendModel) :: Backend
end

function LocalAtomicUpdateBackend.fromSnapshot(snapshot: unknown): Backend
	if type(snapshot) ~= "table" then
		error("BACKEND_SNAPSHOT_INVALID")
	end
	local source = snapshot :: { [string]: unknown }
	if source.schemaVersion ~= 1 or type(source.environment) ~= "string" then
		error("BACKEND_SNAPSHOT_SCHEMA_INVALID")
	end
	local records = source.records
	if type(records) ~= "table" or type(source.clockSeconds) ~= "number" then
		error("BACKEND_SNAPSHOT_RECORDS_INVALID")
	end
	local state = newState(source.clockSeconds :: number)
	for key, value in pairs(records :: { [string]: unknown }) do
		if type(key) ~= "string" or type(value) ~= "table" then
			error("BACKEND_SNAPSHOT_RECORD_INVALID")
		end
		local record = value :: { [string]: unknown }
		if type(record.revision) ~= "number" or record.revision % 1 ~= 0 then
			error("BACKEND_SNAPSHOT_REVISION_INVALID")
		end
		state.records[key] = {
			revision = record.revision :: number,
			value = deepClone(record.value),
		}
	end
	return LocalAtomicUpdateBackend.new({
		environment = source.environment :: string,
		state = state,
	})
end

return table.freeze(LocalAtomicUpdateBackend)
