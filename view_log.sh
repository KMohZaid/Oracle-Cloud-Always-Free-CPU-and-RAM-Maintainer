#!/usr/bin/env bash
set -euo pipefail

CONTAINER_NAME="cpu_maintainer"
LOG_FILE="/var/log/cpu_maintainer.log"

docker_cmd=()
if command -v docker &>/dev/null; then
    if docker info &>/dev/null; then
        docker_cmd=(docker)
    elif [[ "${EUID}" -eq 0 ]]; then
        docker_cmd=(docker)
    elif [[ ! -f "${LOG_FILE}" ]] && command -v sudo &>/dev/null; then
        docker_cmd=(sudo docker)
    fi
fi

if [[ "${#docker_cmd[@]}" -gt 0 ]] && "${docker_cmd[@]}" ps -q -f "name=^/${CONTAINER_NAME}$" | grep -q .; then
    exec "${docker_cmd[@]}" logs -f "${CONTAINER_NAME}"
elif [[ -f "${LOG_FILE}" ]]; then
    exec tail -f "${LOG_FILE}"
elif [[ "${#docker_cmd[@]}" -gt 0 ]] && "${docker_cmd[@]}" ps -aq -f "name=^/${CONTAINER_NAME}$" | grep -q .; then
    exec "${docker_cmd[@]}" logs -f "${CONTAINER_NAME}"
else
    echo "No running '${CONTAINER_NAME}' Docker container and no log file at '${LOG_FILE}' found." >&2
    exit 1
fi
