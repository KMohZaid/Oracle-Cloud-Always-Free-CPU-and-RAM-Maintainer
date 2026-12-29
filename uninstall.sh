#!/usr/bin/env bash
set -euo pipefail

# Uninstaller for Oracle Cloud Always Free CPU & RAM Resource Maintainer

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_NAME="cpu_maintainer"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
VENV_DIR="/root/cpu_maintainer_venv"
LOG_FILE="/var/log/cpu_maintainer.log"

run_root() {
    if [[ "${EUID}" -eq 0 ]]; then
        "$@"
    else
        if ! command -v sudo &>/dev/null; then
            echo "Error: 'sudo' is required when not running as root." >&2
            exit 1
        fi
        sudo "$@"
    fi
}

# Read-only root check that avoids prompting for sudo during initial status detection
can_run_root_noninteractive() {
    [[ "${EUID}" -eq 0 ]] || (command -v sudo &>/dev/null && sudo -n true 2>/dev/null)
}

run_docker() {
    if docker info &>/dev/null; then
        docker "$@"
    else
        run_root docker "$@"
    fi
}

detect_systemd_status() {
    SYSTEMD_DETECTED=0
    SYSTEMD_STATUS="not detected"

    if command -v systemctl &>/dev/null && systemctl is-active --quiet "${SERVICE_NAME}" 2>/dev/null; then
        SYSTEMD_DETECTED=1
        SYSTEMD_STATUS="running"
        return 0
    fi

    if [[ -f "${SERVICE_FILE}" ]] \
        || (command -v systemctl &>/dev/null && systemctl is-enabled --quiet "${SERVICE_NAME}" 2>/dev/null); then
        SYSTEMD_DETECTED=1
        SYSTEMD_STATUS="installed (stopped)"
        return 0
    fi

    if can_run_root_noninteractive; then
        if run_root test -e /root/cpu_maintainer.py \
            || run_root test -e /root/cpu_maintainer.conf \
            || run_root test -d "${VENV_DIR}"; then
            SYSTEMD_DETECTED=1
            SYSTEMD_STATUS="files present (stopped)"
        fi
    fi
}

detect_docker_status() {
    DOCKER_DETECTED=0
    DOCKER_STATUS="not detected"

    if ! command -v docker &>/dev/null; then
        return 0
    fi

    local docker_probe=()
    if docker info &>/dev/null; then
        docker_probe=(docker)
    elif [[ "${EUID}" -eq 0 ]]; then
        docker_probe=(docker)
    elif command -v sudo &>/dev/null && sudo -n docker info &>/dev/null; then
        docker_probe=(sudo docker)
    else
        DOCKER_STATUS="installed (run with sudo to inspect containers)"
        return 0
    fi

    if "${docker_probe[@]}" ps -q -f "name=^/${SERVICE_NAME}$" | grep -q .; then
        DOCKER_DETECTED=1
        DOCKER_STATUS="running"
    elif "${docker_probe[@]}" ps -aq -f "name=^/${SERVICE_NAME}$" | grep -q .; then
        DOCKER_DETECTED=1
        DOCKER_STATUS="installed (stopped)"
    fi
}

uninstall_systemd_mode() {
    echo ""
    echo "=== Uninstalling Systemd Resource Maintainer ==="

    local removed_anything=0

    if command -v systemctl &>/dev/null; then
        if run_root systemctl is-active --quiet "${SERVICE_NAME}" 2>/dev/null; then
            echo "Stopping ${SERVICE_NAME} service..."
            run_root systemctl stop "${SERVICE_NAME}"
            removed_anything=1
        fi

        if run_root systemctl is-enabled --quiet "${SERVICE_NAME}" 2>/dev/null; then
            echo "Disabling ${SERVICE_NAME} service..."
            run_root systemctl disable "${SERVICE_NAME}"
            removed_anything=1
        fi
    fi

    if run_root test -f "${SERVICE_FILE}"; then
        echo "Removing systemd unit file ${SERVICE_FILE}..."
        run_root rm -f "${SERVICE_FILE}"
        removed_anything=1
    fi

    if command -v systemctl &>/dev/null; then
        run_root systemctl daemon-reload
        run_root systemctl reset-failed "${SERVICE_NAME}" 2>/dev/null || true
    fi

    if run_root test -e /root/cpu_maintainer.py; then
        echo "Removing /root/cpu_maintainer.py..."
        run_root rm -f /root/cpu_maintainer.py
        removed_anything=1
    fi

    if run_root test -e /root/cpu_maintainer.conf; then
        echo "Removing /root/cpu_maintainer.conf..."
        run_root rm -f /root/cpu_maintainer.conf
        removed_anything=1
    fi

    if run_root test -d "${VENV_DIR}"; then
        echo "Removing virtual environment ${VENV_DIR}..."
        run_root rm -rf "${VENV_DIR}"
        removed_anything=1
    fi

    if run_root bash -c "compgen -G '${LOG_FILE}*' >/dev/null"; then
        echo "Removing log files (${LOG_FILE}*)..."
        run_root bash -c "rm -f '${LOG_FILE}' '${LOG_FILE}'.*"
        removed_anything=1
    fi

    if [[ "${removed_anything}" -eq 1 ]]; then
        echo "Systemd installation successfully uninstalled."
        echo "Note: System Python3/pip packages were left intact."
    else
        echo "No systemd installation files or service found."
    fi
}

uninstall_docker_mode() {
    echo ""
    echo "=== Uninstalling Docker Resource Maintainer ==="

    if ! command -v docker &>/dev/null; then
        echo "Docker is not installed; nothing to uninstall."
        return 0
    fi

    local removed_anything=0
    local compose_cmd=()

    if run_docker compose version &>/dev/null; then
        compose_cmd=(compose)
    elif command -v docker-compose &>/dev/null; then
        compose_cmd=(standalone)
    fi

    if [[ -f "${SCRIPT_DIR}/docker-compose.yml" ]] && [[ "${#compose_cmd[@]}" -gt 0 ]]; then
        echo "Stopping and removing Docker Compose stack (container, network, local image)..."
        cd "${SCRIPT_DIR}"
        if [[ "${compose_cmd[0]}" == "compose" ]]; then
            run_docker compose down --rmi local --remove-orphans
        elif docker info &>/dev/null; then
            docker-compose down --rmi local --remove-orphans
        else
            run_root docker-compose down --rmi local --remove-orphans
        fi
        removed_anything=1
    fi

    if run_docker ps -aq -f "name=^/${SERVICE_NAME}$" | grep -q .; then
        echo "Removing remaining container '${SERVICE_NAME}'..."
        run_docker rm -f "${SERVICE_NAME}" >/dev/null
        removed_anything=1
    fi

    if [[ "${removed_anything}" -eq 1 ]]; then
        echo "Docker installation successfully uninstalled."
        echo "Note: Docker Engine and user group membership were left intact."
    else
        echo "No Docker container or Compose setup found for '${SERVICE_NAME}'."
    fi
}

select_uninstall_mode() {
    if [[ "${1:-}" == "--systemd" ]]; then
        UNINSTALL_MODE="systemd"
        return 0
    elif [[ "${1:-}" == "--docker" ]]; then
        UNINSTALL_MODE="docker"
        return 0
    elif [[ "${1:-}" == "--both" || "${1:-}" == "--all" ]]; then
        UNINSTALL_MODE="both"
        return 0
    elif [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
        echo "Usage: $0 [--systemd | --docker | --both]"
        exit 0
    fi

    detect_systemd_status
    detect_docker_status

    echo "=============================================="
    echo "  Oracle Cloud Resource Maintainer Uninstaller"
    echo "=============================================="
    echo ""
    echo "Detected installations:"
    echo "  - Systemd: ${SYSTEMD_STATUS}"
    echo "  - Docker:  ${DOCKER_STATUS}"
    echo ""
    echo "Choose which installation to uninstall:"
    echo "  1) Systemd (default)"
    echo "  2) Docker"
    echo "  3) Both (Systemd + Docker)"
    echo ""

    while true; do
        read -r -p "Enter your choice [1-3] (default: 1): " choice
        case "${choice,,}" in
            ""|"1"|"systemd")
                UNINSTALL_MODE="systemd"
                break
                ;;
            "2"|"docker")
                UNINSTALL_MODE="docker"
                break
                ;;
            "3"|"both"|"all")
                UNINSTALL_MODE="both"
                break
                ;;
            *)
                echo "Invalid option. Please enter 1 (Systemd), 2 (Docker), or 3 (Both)."
                ;;
        esac
    done
}

select_uninstall_mode "${1:-}"

case "${UNINSTALL_MODE}" in
    systemd)
        uninstall_systemd_mode
        ;;
    docker)
        uninstall_docker_mode
        ;;
    both)
        uninstall_systemd_mode
        uninstall_docker_mode
        ;;
esac
