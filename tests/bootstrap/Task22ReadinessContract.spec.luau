--!strict

local Suite = require("./Task22ReadinessContractSuite")
local Readiness = require("./Task22ReadinessContract")

local failed = 0
for _, caseResult in Suite.run(Readiness) do
	print("TODO22_LUAU_SEAM_CASE", caseResult.name, caseResult.observed, caseResult.passed)
	if not caseResult.passed then
		failed += 1
	end
end

assert(failed == 0, `TODO22_LUAU_SEAM_FAILURES: {failed}`)
print("TODO22_LUAU_SEAM_GREEN")
