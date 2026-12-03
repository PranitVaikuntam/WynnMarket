#!/usr/bin/env bash
set -euo pipefail

TAG="${1:-wynnmarket-headless:local}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# HeadlessMC 3.0.0's own account storage: a directory of two small JSON files
# (default/.accounts.json, last/.accounts.json), not the single-file format the old
# 2.10.0-based image used. Log in once with:
#   docker run --rm -i --mount type=bind,source=<this dir>,target=/home/default/.local/share/headlessmc/.auth \
#     wynnmarket-headless:local java -jar /deployments/quarkus-run.jar account login
SOURCE_AUTH_DIR="${LOCAL_AUTH_DIR:-${ROOT_DIR}/auth/headlessmc-v3}"
LOCAL_AUTH_DIR="${ROOT_DIR}/auth-local"
CONTAINER_NAME="${LOCAL_CONTAINER_NAME:-wynnmarket-local-test}"

find "${SOURCE_AUTH_DIR}" -name '.accounts.json' -size +0c 2>/dev/null | grep -q . || {
  echo "Missing auth directory or empty accounts: ${SOURCE_AUTH_DIR}" >&2
  echo "Log in first (see this script's comments for the exact command)." >&2
  exit 2
}

rm -rf "${LOCAL_AUTH_DIR}"
mkdir -p "${LOCAL_AUTH_DIR}"
cp -r "${SOURCE_AUTH_DIR}/." "${LOCAL_AUTH_DIR}/"
find "${LOCAL_AUTH_DIR}" -type d -exec chmod 700 {} +
find "${LOCAL_AUTH_DIR}" -type f -exec chmod 600 {} +

docker rm -f "${CONTAINER_NAME}" >/dev/null 2>&1 || true

docker_args=(
  run
  --rm
  --detach
  --interactive
  --name "${CONTAINER_NAME}"
  --mount "type=bind,source=${LOCAL_AUTH_DIR},target=/home/default/.local/share/headlessmc/.auth"
  --env "SERVER_ADDRESS=${SERVER_ADDRESS:-play.wynncraft.com}"
  --env "WYNNMARKET_AWS_REGION=${WYNNMARKET_AWS_REGION:-us-east-1}"
  --env "WYNNMARKET_DYNAMODB_TABLE=${WYNNMARKET_DYNAMODB_TABLE:-wynnmarket-trade-market-listings}"
  --env "WYNNMARKET_STARTUP_TIMEOUT_SECONDS=${WYNNMARKET_STARTUP_TIMEOUT_SECONDS:-600}"
  --env "WYNNMARKET_SCAN_TIMEOUT_SECONDS=${WYNNMARKET_SCAN_TIMEOUT_SECONDS:-600}"
  --env "ALSOFT_DRIVERS=null"
)

aws_config_dir="${AWS_CONFIG_DIR:-${HOME}/.aws}"
if [[ -d "${aws_config_dir}" ]]; then
  docker_args+=(--mount "type=bind,source=${aws_config_dir},target=/home/default/.aws,readonly")
fi

# The image name/tag must be the last docker-run flag -- anything appended after it on the
# command line is treated as the container's command, overriding its Dockerfile CMD.
docker_args+=("${TAG}")

docker "${docker_args[@]}"

cat <<EOF

Started ${CONTAINER_NAME} in the background.

Follow logs:
  docker logs -f ${CONTAINER_NAME}

The game auto-connects and auto-accepts Wynncraft's resource-pack prompt if it appears --
no manual steps needed. If you ever need to drive it manually anyway:
  echo "gui" | docker attach --sig-proxy=false ${CONTAINER_NAME}
  echo "click <id>" | docker attach --sig-proxy=false ${CONTAINER_NAME}
EOF
