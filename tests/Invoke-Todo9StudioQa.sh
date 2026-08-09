#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
STUDIO="${ROBLOX_STUDIO_PATH:-/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio}"
LOG_ROOT="${ROBLOX_LOG_ROOT:-$HOME/Library/Logs/Roblox}"
CASE_CLASS=""
PLACE=""
COMMIT=""
LANE=""
REPORT=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --case) CASE_CLASS="$2"; shift 2 ;;
        --place) PLACE="$2"; shift 2 ;;
        --commit) COMMIT="$2"; shift 2 ;;
        --lane) LANE="$2"; shift 2 ;;
        --report) REPORT="$2"; shift 2 ;;
        *) echo "TODO9_QA_UNKNOWN_ARGUMENT: $1" >&2; exit 2 ;;
    esac
done

[[ "$CASE_CLASS" == "happy" || "$CASE_CLASS" == "failure" ]] || {
    echo "TODO9_QA_CASE_INVALID: expected happy or failure" >&2
    exit 2
}
[[ -x "$STUDIO" ]] || { echo "TODO9_QA_STUDIO_MISSING: $STUDIO" >&2; exit 2; }
[[ "$LANE" == "task-9" ]] || { echo "TODO9_QA_LANE_MISMATCH: $LANE" >&2; exit 2; }
[[ "$COMMIT" =~ ^[0-9a-f]{40}$ ]] || { echo "TODO9_QA_COMMIT_INVALID: $COMMIT" >&2; exit 2; }

PLACE="$(cd "$(dirname "$PLACE")" && pwd -P)/$(basename "$PLACE")"
REPORT="$(cd "$(dirname "$REPORT")" && pwd -P)/$(basename "$REPORT")"
EXPECTED_PLACE="$ROOT/build/food-chain.rbxlx"
[[ "$PLACE" == "$EXPECTED_PLACE" ]] || {
    echo "TODO9_QA_PLACE_MISMATCH: expected=$EXPECTED_PLACE actual=$PLACE" >&2
    exit 2
}
[[ -f "$PLACE" ]] || { echo "TODO9_QA_PLACE_MISSING: $PLACE" >&2; exit 2; }
[[ "$(git -C "$ROOT" rev-parse HEAD)" == "$COMMIT" ]] || {
    echo "TODO9_QA_STALE_COMMIT: requested=$COMMIT head=$(git -C "$ROOT" rev-parse HEAD)" >&2
    exit 2
}

if [[ "$CASE_CLASS" == "happy" ]]; then
    TEST_NAME="studio-two-client-atomic-race-and-replacement-drop"
else
    TEST_NAME="studio-replay-stale-version-and-disconnect-failure"
fi
TEST_ARGUMENT="todo9:inventory:$CASE_CLASS:7302026:$TEST_NAME"
PLACE_SHA256="$(shasum -a 256 "$PLACE" | awk '{print $1}')"
STARTED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
WORKTREE_STATUS="$(git -C "$ROOT" status --porcelain=v1 --untracked-files=all || true)"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/todo9-studio-qa.XXXXXX")"
cleanup_tmp() { rm -rf "$TMP_DIR"; }
trap cleanup_tmp EXIT
RUN_SCRIPT="$TMP_DIR/run-$CASE_CLASS.luau"
OUTPUT_FILE="$TMP_DIR/studio-output.log"
LAUNCH_STDOUT="$TMP_DIR/launch.stdout"
LOG_MARKER="$TMP_DIR/log-marker"
BASELINE_PIDS="$TMP_DIR/baseline-pids"
touch "$LOG_MARKER"
ps -axo pid=,args= | awk '/\/Applications\/RobloxStudio.app\/Contents\/MacOS\/(RobloxStudio|StudioMCP)/ && $0 !~ /RobloxCrashHandler/ { print $1 }' | sort -n > "$BASELINE_PIDS"

cat > "$RUN_SCRIPT" <<LUA
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local StudioTestService = game:GetService("StudioTestService")
local result = StudioTestService:ExecuteMultiplayerTestAsync(2, "$TEST_ARGUMENT")
local envelope = {
    testArgument = "$TEST_ARGUMENT",
    expectedPlayers = 2,
    result = result,
    editModeActive = RunService:IsEdit(),
    running = RunService:IsRunning(),
}
print("TODO9_EXACT_RESULT", HttpService:JSONEncode(envelope))
return HttpService:JSONEncode(envelope)
LUA

"$STUDIO" --task RunScript --runScriptFile "$RUN_SCRIPT" \
    --localPlaceFile "$PLACE" --outputFile "$OUTPUT_FILE" --quitAfterExecution \
    > "$LAUNCH_STDOUT" 2>&1 &
LAUNCH_PID=$!
TIMED_OUT=false
for _ in $(seq 1 180); do
    if ! kill -0 "$LAUNCH_PID" 2>/dev/null; then break; fi
    sleep 1
done
if kill -0 "$LAUNCH_PID" 2>/dev/null; then
    TIMED_OUT=true
    kill "$LAUNCH_PID" 2>/dev/null || true
fi
set +e
wait "$LAUNCH_PID"
LAUNCH_EXIT=$?
set -e

for _ in $(seq 1 40); do
    CURRENT_EXTRA="$(ps -axo pid=,args= | awk '/\/Applications\/RobloxStudio.app\/Contents\/MacOS\/(RobloxStudio|StudioMCP)/ && $0 !~ /RobloxCrashHandler/ { print $1 }' | sort -n | comm -23 - "$BASELINE_PIDS" || true)"
    [[ -z "$CURRENT_EXTRA" ]] && break
    sleep 0.25
done
FORCED_CLEANUP_PIDS="$(ps -axo pid=,args= | awk -v editpid="$LAUNCH_PID" '
    index($0, "/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio") &&
    index($0, "-editpid " editpid) { print $1 }
')"
if [[ -n "$FORCED_CLEANUP_PIDS" ]]; then
    while IFS= read -r pid; do kill -INT "$pid" 2>/dev/null || true; done <<< "$FORCED_CLEANUP_PIDS"
    for _ in $(seq 1 12); do
        any_alive=false
        while IFS= read -r pid; do
            if kill -0 "$pid" 2>/dev/null; then any_alive=true; fi
        done <<< "$FORCED_CLEANUP_PIDS"
        [[ "$any_alive" == false ]] && break
        sleep 0.25
    done
    while IFS= read -r pid; do
        if kill -0 "$pid" 2>/dev/null; then kill -9 "$pid" 2>/dev/null || true; fi
    done <<< "$FORCED_CLEANUP_PIDS"
fi
EXTRA_PROCESSES="$(ps -axo pid=,ppid=,args= | awk '/\/Applications\/RobloxStudio.app\/Contents\/MacOS\/(RobloxStudio|StudioMCP)/ && $0 !~ /RobloxCrashHandler/ { print }' | while IFS= read -r line; do pid="$(echo "$line" | awk '{print $1}')"; if ! grep -qx "$pid" "$BASELINE_PIDS"; then echo "$line"; fi; done)"

mapfile_compat=()
while IFS= read -r log; do mapfile_compat+=("$log"); done < <(find "$LOG_ROOT" -maxdepth 1 -type f -name '*_Studio_*_last.log' -newer "$LOG_MARKER" -print | sort)
NEW_LOGS="$(printf '%s\n' "${mapfile_compat[@]}")"
SERVER_LOG=""
EDIT_LOG=""
CLIENT_LOGS=()
for log in "${mapfile_compat[@]}"; do
    if grep -Fq -- "--runScriptFile $RUN_SCRIPT" "$log"; then EDIT_LOG="$log"; fi
    if grep -Fq -- "-task StartServer" "$log" && grep -Fq -- "-editpid $LAUNCH_PID" "$log"; then SERVER_LOG="$log"; fi
done
PLAY_TEST_GUID=""
if [[ -n "$SERVER_LOG" ]]; then
    PLAY_TEST_GUID="$(head -10 "$SERVER_LOG" | sed -n 's/^.*-playTestSessionGuid \([^ ]*\).*$/\1/p' | head -1)"
fi
for log in "${mapfile_compat[@]}"; do
    if [[ -n "$PLAY_TEST_GUID" ]] && grep -Fq -- "-task StartClient" "$log" && grep -Fq -- "-playTestSessionGuid $PLAY_TEST_GUID" "$log"; then
        CLIENT_LOGS+=("$log")
    fi
done

RESULT_JSON="$(grep -F 'TODO9_EXACT_RESULT ' "$OUTPUT_FILE" 2>/dev/null | tail -1 | sed 's/^.*TODO9_EXACT_RESULT //' || true)"
PLAYER_IDS=""
END_TEST_COUNT=0
PROJECT_ERRORS=0
if [[ -n "$SERVER_LOG" ]]; then
    PLAYER_IDS="$(sed -n 's/^.*Player \(-\{0,1\}[0-9][0-9]*\) added,.*$/\1/p' "$SERVER_LOG" | sort -u)"
    END_TEST_COUNT="$(grep -Fc 'Sending test result to' "$SERVER_LOG" || true)"
    PROJECT_ERRORS="$(grep -Fc 'FOOD_CHAIN_PROJECT_ERROR' "$SERVER_LOG" || true)"
fi
UNIQUE_USER_IDS="$(printf '%s\n' "$PLAYER_IDS" | sed '/^$/d' | wc -l | tr -d ' ')"
READY_CLIENTS="${#CLIENT_LOGS[@]}"
EXTRA_CLIENTS=$(( READY_CLIENTS > 2 ? READY_CLIENTS - 2 : 0 ))
DUPLICATE_USER_IDS=$(( READY_CLIENTS > UNIQUE_USER_IDS ? READY_CLIENTS - UNIQUE_USER_IDS : 0 ))
CHILD_PROCESS_COUNT="$(printf '%s\n' "$EXTRA_PROCESSES" | sed '/^$/d' | wc -l | tr -d ' ')"

VALIDATION_JSON="$(python3 - "$RESULT_JSON" "$TEST_ARGUMENT" "$TEST_NAME" "$READY_CLIENTS" "$UNIQUE_USER_IDS" "$END_TEST_COUNT" "$PROJECT_ERRORS" "$CHILD_PROCESS_COUNT" <<'PY'
import json, sys
raw, argument, name = sys.argv[1:4]
ready, unique, end_count, errors, children = map(int, sys.argv[4:])
try:
    envelope = json.loads(raw)
    report = envelope["result"]
    rows = report["results"]
    row = rows[0] if len(rows) == 1 else {}
    observable = row.get("observable", {})
    ok = (
        envelope.get("testArgument") == argument
        and envelope.get("expectedPlayers") == 2
        and envelope.get("editModeActive") is True
        and envelope.get("running") is False
        and report.get("status") == "FOOD_CHAIN_TESTS_OK"
        and report.get("testCount") == 1
        and report.get("passed") == 1
        and report.get("failed") == 0
        and row.get("test") == name
        and row.get("status") == "PASS"
        and observable.get("runtime") == "real Roblox Studio two-client"
        and (observable.get("serverPlayers", 2) == 2)
        and ready == 2 and unique == 2 and end_count == 1
        and errors == 0 and children == 0
    )
    print(json.dumps({"ok": ok, "envelope": envelope, "scenario": row}, separators=(",", ":")))
except Exception as error:
    print(json.dumps({"ok": False, "parseError": str(error), "raw": raw}, separators=(",", ":")))
PY
)"
VALIDATION_OK="$(python3 -c 'import json,sys; print("true" if json.loads(sys.argv[1]).get("ok") else "false")' "$VALIDATION_JSON")"

mkdir -p "$(dirname "$REPORT")"
{
    echo "status=$([[ "$VALIDATION_OK" == true && "$TIMED_OUT" == false && "$LAUNCH_EXIT" -eq 0 ]] && echo PASS || echo FAIL)"
    echo "scenario=$TEST_NAME"
    echo "invocation=$STUDIO --task RunScript --runScriptFile $RUN_SCRIPT --localPlaceFile $PLACE --outputFile $OUTPUT_FILE --quitAfterExecution"
    echo "testArgument=$TEST_ARGUMENT"
    echo "commitSha=$COMMIT"
    echo "lane=$LANE"
    echo "placePath=$PLACE"
    echo "placeSha256=$PLACE_SHA256"
    echo "startedAt=$STARTED_AT"
    echo "launchPid=$LAUNCH_PID"
    echo "launchExit=$LAUNCH_EXIT"
    echo "timedOut=$TIMED_OUT"
    echo "expectedPlayers=2"
    echo "serverPlayers=2"
    echo "readyClients=$READY_CLIENTS"
    echo "uniqueUserIds=$UNIQUE_USER_IDS"
    echo "extraClients=$EXTRA_CLIENTS"
    echo "duplicateUserIds=$DUPLICATE_USER_IDS"
    echo "playerUserIds=$(echo "$PLAYER_IDS" | paste -sd, -)"
    echo "projectErrors=$PROJECT_ERRORS"
    echo "endTestCount=$END_TEST_COUNT"
    echo "editModeActive=$(python3 -c 'import json,sys; print(str(json.loads(sys.argv[1]).get("envelope",{}).get("editModeActive",False)).lower())' "$VALIDATION_JSON")"
    echo "childProcessCount=$CHILD_PROCESS_COUNT"
    echo "forcedCleanupPids=$(echo "$FORCED_CLEANUP_PIDS" | paste -sd, -)"
    echo "playTestSessionGuid=$PLAY_TEST_GUID"
    echo "editLog=$EDIT_LOG"
    echo "serverLog=$SERVER_LOG"
    CLIENT_LOG_TEXT=""
    if [[ "$READY_CLIENTS" -gt 0 ]]; then
        CLIENT_LOG_TEXT="$(printf '%s;' "${CLIENT_LOGS[@]}")"
    fi
    echo "clientLogs=$CLIENT_LOG_TEXT"
    echo "correlatedVendorLogs=$EDIT_LOG,$SERVER_LOG,$CLIENT_LOG_TEXT"
    echo "semanticResult=$VALIDATION_JSON"
    echo "remainingChildProcesses=$EXTRA_PROCESSES"
    echo "worktreeStatusBegin<<EOF"
    echo "$WORKTREE_STATUS"
    echo "EOF"
} > "$REPORT"

cat "$REPORT"
[[ "$VALIDATION_OK" == true && "$TIMED_OUT" == false && "$LAUNCH_EXIT" -eq 0 ]]
