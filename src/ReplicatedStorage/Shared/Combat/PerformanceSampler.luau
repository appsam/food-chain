--!strict

export type RawPerformanceSeries = {
	ackSamplesMs: { number },
	convergenceSamplesMs: { number },
	frameDurationsMs: { number },
	luaHeapMiB: { number },
	totalMemoryMiB: { number },
	instanceCounts: { number },
	remoteInboundKiBps: { number },
	remoteOutboundKiBps: { number },
	remoteCombinedKiBps: { number },
}

export type Observation = {
	intervalSeconds: number,
	inboundKiBps: number,
	outboundKiBps: number,
	combinedKiBps: number,
}

export type Config = {
	sampleCount: number,
	frameWarmupSamples: number,
	observationWarmupSamples: number,
	observationHz: number,
	intentHz: number,
	intentCount: number,
}

export type State = {
	config: Config,
	frameIndex: number,
	frameDurationsSeconds: { number },
	observationIndex: number,
	observationElapsedSeconds: number,
	observationInboundBytes: number,
	observationOutboundBytes: number,
	observationMeasuredSeconds: number,
	observations: { Observation },
	intentElapsedSeconds: number,
	intentCount: number,
	intentScheduledSeconds: { number },
}

local RAW_VECTOR_NAMES = table.freeze({
	"ackSamplesMs",
	"convergenceSamplesMs",
	"frameDurationsMs",
	"luaHeapMiB",
	"totalMemoryMiB",
	"instanceCounts",
	"remoteInboundKiBps",
	"remoteOutboundKiBps",
	"remoteCombinedKiBps",
})

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function newRawSeries(): RawPerformanceSeries
	return {
		ackSamplesMs = {},
		convergenceSamplesMs = {},
		frameDurationsMs = {},
		luaHeapMiB = {},
		totalMemoryMiB = {},
		instanceCounts = {},
		remoteInboundKiBps = {},
		remoteOutboundKiBps = {},
		remoteCombinedKiBps = {},
	}
end

local function rawVector(series: RawPerformanceSeries, name: string): { number }
	if name == "ackSamplesMs" then
		return series.ackSamplesMs
	elseif name == "convergenceSamplesMs" then
		return series.convergenceSamplesMs
	elseif name == "frameDurationsMs" then
		return series.frameDurationsMs
	elseif name == "luaHeapMiB" then
		return series.luaHeapMiB
	elseif name == "totalMemoryMiB" then
		return series.totalMemoryMiB
	elseif name == "instanceCounts" then
		return series.instanceCounts
	elseif name == "remoteInboundKiBps" then
		return series.remoteInboundKiBps
	elseif name == "remoteOutboundKiBps" then
		return series.remoteOutboundKiBps
	end
	return series.remoteCombinedKiBps
end

local function sourceVector(values: { [string]: unknown }, name: string): unknown
	return values[name]
end

local function appendValidatedChunk(
	destination: RawPerformanceSeries,
	startIndex: number,
	values: unknown,
	maximumChunkLength: number
): (boolean, string?)
	if type(values) ~= "table" then
		return false, "RAW_SAMPLE_VALUES_INVALID"
	end
	local source = values :: { [string]: unknown }
	local expectedStart = #destination.ackSamplesMs + 1
	if startIndex ~= expectedStart then
		return false, "RAW_SAMPLE_ORDER_INVALID"
	end
	for _, name in RAW_VECTOR_NAMES do
		if #rawVector(destination, name) + 1 ~= expectedStart then
			return false, "RAW_SAMPLE_DESTINATION_LENGTH_INVALID"
		end
	end
	local rowLength: number? = nil
	for _, name in RAW_VECTOR_NAMES do
		local candidate = sourceVector(source, name)
		if type(candidate) ~= "table" then
			return false, "RAW_SAMPLE_VALUES_INVALID"
		end
		local vector = candidate :: { unknown }
		if rowLength == nil then
			rowLength = #vector
		elseif #vector ~= rowLength then
			return false, "RAW_SAMPLE_ROW_LENGTH_INVALID"
		end
	end
	if rowLength == nil or rowLength <= 0 or rowLength > maximumChunkLength then
		return false, "RAW_SAMPLE_ROW_LENGTH_INVALID"
	end
	for _, name in RAW_VECTOR_NAMES do
		local vector = sourceVector(source, name) :: { unknown }
		for _, value in vector do
			if type(value) ~= "number" or not finite(value) or value < 0 then
				return false, "RAW_SAMPLE_INVALID"
			end
		end
	end
	for _, name in RAW_VECTOR_NAMES do
		local target = rawVector(destination, name)
		local vector = sourceVector(source, name) :: { number }
		for _, value in vector do
			table.insert(target, value)
		end
	end
	return true, nil
end

local function hasExactRawLengths(series: RawPerformanceSeries, expectedLength: number): boolean
	for _, name in RAW_VECTOR_NAMES do
		if #rawVector(series, name) ~= expectedLength then
			return false
		end
	end
	return true
end

local function new(config: Config): State
	assert(config.sampleCount > 0, "sampleCount must be positive")
	assert(config.frameWarmupSamples >= 0, "frameWarmupSamples must be nonnegative")
	assert(config.observationWarmupSamples >= 0, "observationWarmupSamples must be nonnegative")
	assert(config.observationHz > 0 and config.observationHz <= 100, "observationHz must be 1..100")
	assert(config.intentHz > 0, "intentHz must be positive")
	assert(config.intentCount >= 0, "intentCount must be nonnegative")
	return {
		config = config,
		frameIndex = 0,
		frameDurationsSeconds = {},
		observationIndex = 0,
		observationElapsedSeconds = 0,
		observationInboundBytes = 0,
		observationOutboundBytes = 0,
		observationMeasuredSeconds = 0,
		observations = {},
		intentElapsedSeconds = 0,
		intentCount = 0,
		intentScheduledSeconds = {},
	}
end

local function recordFrame(state: State, deltaSeconds: number)
	assert(finite(deltaSeconds) and deltaSeconds > 0, "deltaSeconds must be positive and finite")
	local config = state.config
	state.frameIndex += 1
	if
		state.frameIndex > config.frameWarmupSamples
		and #state.frameDurationsSeconds < config.sampleCount
	then
		table.insert(state.frameDurationsSeconds, deltaSeconds)
	end
end

local function advanceTime(
	state: State,
	deltaSeconds: number,
	inboundBytes: number,
	outboundBytes: number
)
	assert(finite(deltaSeconds) and deltaSeconds > 0, "deltaSeconds must be positive and finite")
	assert(
		finite(inboundBytes) and inboundBytes >= 0,
		"inboundBytes must be nonnegative and finite"
	)
	assert(
		finite(outboundBytes) and outboundBytes >= 0,
		"outboundBytes must be nonnegative and finite"
	)
	local config = state.config
	state.intentElapsedSeconds += deltaSeconds
	local intentInterval = 1 / config.intentHz
	while
		state.intentElapsedSeconds + 1e-9 >= intentInterval
		and state.intentCount < config.intentCount
	do
		state.intentElapsedSeconds -= intentInterval
		state.intentCount += 1
		table.insert(state.intentScheduledSeconds, state.intentCount / config.intentHz)
	end

	if #state.observations >= config.sampleCount then
		return
	end
	local observationInterval = 1 / config.observationHz
	local remainingSeconds = deltaSeconds
	local remainingInbound = inboundBytes
	local remainingOutbound = outboundBytes
	while remainingSeconds > 1e-9 and #state.observations < config.sampleCount do
		local sliceSeconds =
			math.min(remainingSeconds, observationInterval - state.observationElapsedSeconds)
		local fraction = sliceSeconds / remainingSeconds
		local sliceInbound = remainingInbound * fraction
		local sliceOutbound = remainingOutbound * fraction
		state.observationElapsedSeconds += sliceSeconds
		state.observationInboundBytes += sliceInbound
		state.observationOutboundBytes += sliceOutbound
		remainingSeconds -= sliceSeconds
		remainingInbound -= sliceInbound
		remainingOutbound -= sliceOutbound
		if state.observationElapsedSeconds + 1e-9 >= observationInterval then
			state.observationIndex += 1
			if state.observationIndex > config.observationWarmupSamples then
				local denominator = observationInterval * 1024
				local inboundRate = state.observationInboundBytes / denominator
				local outboundRate = state.observationOutboundBytes / denominator
				table.insert(state.observations, {
					intervalSeconds = observationInterval,
					inboundKiBps = inboundRate,
					outboundKiBps = outboundRate,
					combinedKiBps = inboundRate + outboundRate,
				})
				state.observationMeasuredSeconds = #state.observations / config.observationHz
			end
			state.observationElapsedSeconds = 0
			state.observationInboundBytes = 0
			state.observationOutboundBytes = 0
		end
	end
end

local function step(state: State, deltaSeconds: number, inboundBytes: number, outboundBytes: number)
	recordFrame(state, deltaSeconds)
	advanceTime(state, deltaSeconds, inboundBytes, outboundBytes)
end

local function isComplete(state: State): boolean
	return #state.frameDurationsSeconds == state.config.sampleCount
		and #state.observations == state.config.sampleCount
		and state.intentCount == state.config.intentCount
end

local function percentile(values: { number }, fraction: number): number
	assert(#values > 0, "percentile requires values")
	local ordered = table.clone(values)
	table.sort(ordered)
	return ordered[math.clamp(math.ceil(#ordered * fraction), 1, #ordered)]
end

local function maximum(values: { number }): number
	assert(#values > 0, "maximum requires values")
	local result = -math.huge
	for _, value in values do
		result = math.max(result, value)
	end
	return result
end

return table.freeze({
	RawVectorNames = RAW_VECTOR_NAMES,
	newRawSeries = newRawSeries,
	appendValidatedChunk = appendValidatedChunk,
	hasExactRawLengths = hasExactRawLengths,
	new = new,
	recordFrame = recordFrame,
	advanceTime = advanceTime,
	step = step,
	isComplete = isComplete,
	percentile = percentile,
	maximum = maximum,
})
