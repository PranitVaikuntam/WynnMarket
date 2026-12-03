#!/usr/bin/env bash
set -euo pipefail

# Entrypoint for the HeadlessMC 3.0.0 Quarkus CLI. This version has no `connect` launch flag
# that actually works -- the only thing that works is sending `connect <server>` as a *live*
# command to the running client, through hmc-specifics' in-game command reader, over a stdin
# stream that never hits EOF. This script launches the game with its stdin wired to a FIFO we
# keep open for the whole container lifetime, waits for the client to finish its one-time
# startup (texture atlas + shader setup, signaled by the last "blur" shader warning), then
# writes the connect command into that FIFO.
HMC_JAR="/deployments/quarkus-run.jar"
MINECRAFT_VERSION="${WYNNMARKET_MINECRAFT_VERSION:-1.21.11}"
LAUNCH_PROFILE="${WYNNMARKET_LAUNCH_PROFILE:-fabric ${MINECRAFT_VERSION}}"
AUTH_DIR="${WYNNMARKET_AUTH_DIR:-/home/default/.local/share/headlessmc/.auth}"
REQUIRE_AUTH="${WYNNMARKET_REQUIRE_AUTH:-true}"
HEALTH_MARKER="${WYNNMARKET_HEALTH_MARKER:-/tmp/wynnmarket/last-valid-scan}"
RUNTIME_DIR="${WYNNMARKET_RUNTIME_DIR:-/tmp/wynnmarket}"
COMMAND_FIFO="${RUNTIME_DIR}/commands.fifo"
OUTPUT_LOG="${RUNTIME_DIR}/output.log"
READY_TIMEOUT_SECONDS="${WYNNMARKET_READY_TIMEOUT_SECONDS:-180}"
READY_MARKER_PATTERN="${WYNNMARKET_READY_MARKER_PATTERN:-unsupported uniform  in minecraft:blur/5}"

if [[ "${REQUIRE_AUTH}" == "true" ]] \
	&& ! find "${AUTH_DIR}" -name '.accounts.json' -size +0c 2>/dev/null | grep -q .; then
	echo "event=authentication_missing dir=${AUTH_DIR}" >&2
	exit 65
fi

mkdir -p "${RUNTIME_DIR}" "$(dirname "${HEALTH_MARKER}")"
rm -f "${COMMAND_FIFO}" "${HEALTH_MARKER}" "${OUTPUT_LOG}"
mkfifo "${COMMAND_FIFO}"
touch "${OUTPUT_LOG}"

HMC_PID=""
RELAY_PID=""
cleanup() {
	if [[ -n "${HMC_PID}" ]] && kill -0 "${HMC_PID}" 2>/dev/null; then
		kill -TERM "${HMC_PID}" 2>/dev/null || true
		wait "${HMC_PID}" 2>/dev/null || true
	fi
	[[ -n "${RELAY_PID}" ]] && kill "${RELAY_PID}" 2>/dev/null || true
	exec 3>&- 2>/dev/null || true
	rm -f "${COMMAND_FIFO}"
}
trap cleanup EXIT INT TERM

echo "event=supervisor_start server=${SERVER_ADDRESS:-} profile=${LAUNCH_PROFILE}"

# Start the game reading from the FIFO before opening our own writer, so the writer's open
# unblocks the reader's open -- same ordering that has to hold for any FIFO handshake.
# shellcheck disable=SC2086
java -jar "${HMC_JAR}" launch ${LAUNCH_PROFILE} -lwjgl < "${COMMAND_FIFO}" > >(tee "${OUTPUT_LOG}") 2>&1 &
HMC_PID=$!
exec 3> "${COMMAND_FIFO}"

# Relay anything the container receives on its own stdin (e.g. typed through `docker attach`)
# into the same FIFO the automatic connect command below uses. Without this, manual commands
# sent via `docker attach` land on this script's unread stdin and never reach the game at all --
# the game's stdin is the FIFO above, not this container's top-level stdin.
while IFS= read -r line; do
	printf '%s\n' "${line}" >&3
done <&0 &
RELAY_PID=$!

echo "event=launch_requested profile=${LAUNCH_PROFILE}"

elapsed=0
while ! grep -qF "${READY_MARKER_PATTERN}" "${OUTPUT_LOG}" 2>/dev/null; do
	if ! kill -0 "${HMC_PID}" 2>/dev/null; then
		echo "event=launch_exited_before_ready" >&2
		exit 1
	fi
	sleep 1
	elapsed=$((elapsed + 1))
	if (( elapsed >= READY_TIMEOUT_SECONDS )); then
		echo "event=ready_timeout elapsed_seconds=${elapsed}" >&2
		break
	fi
done

echo "event=connect_requested server=${SERVER_ADDRESS}"
printf 'connect %s\n' "${SERVER_ADDRESS}" >&3

# The mod's own AuctionScannerManager/AuctionStartupStateMachine handles everything from here:
# accepting Wynncraft's resource pack prompt, clicking through to the trade market, and
# reacting once that screen is open. Doing that here too (blindly clicking screen positions
# from the shell, with no visibility into whether the mod already acted) would race with it.

wait "${HMC_PID}"
exit_code=$?
echo "event=headlessmc_exit exit_code=${exit_code}" >&2
exit "${exit_code}"
