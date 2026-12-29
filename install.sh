#!/usr/bin/env bash
set -euo pipefail

# Auto Installer for Oracle Cloud Always Free CPU & RAM Resource Maintainer

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_NAME="cpu_maintainer"
VENV_DIR="/root/cpu_maintainer_venv"

if [[ "${EUID}" -eq 0 ]]; then
    TARGET_USER="${SUDO_USER:-root}"
else
    TARGET_USER="$(id -un)"
fi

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

install_packages() {
    if command -v apt-get &>/dev/null; then
        run_root apt-get update
        run_root apt-get install -y "$@"
    elif command -v dnf &>/dev/null; then
        run_root dnf install -y "$@"
    elif command -v yum &>/dev/null; then
        run_root yum install -y "$@"
    else
        echo "Error: Unsupported package manager. Please install required packages manually: $*" >&2
        exit 1
    fi
}

ensure_docker_installed() {
    if ! command -v docker &>/dev/null; then
        echo "Docker not found. Installing Docker..."
        if ! command -v curl &>/dev/null; then
            install_packages curl
        fi
        curl -fsSL https://get.docker.com | run_root sh
    else
        echo "Docker is already installed: $(docker --version)"
    fi

    if command -v systemctl &>/dev/null; then
        if ! run_root systemctl is-active --quiet docker; then
            echo "Enabling and starting Docker service..."
            run_root systemctl enable --now docker
        fi
    fi
}

ensure_docker_compose_installed() {
    if run_root docker compose version &>/dev/null; then
        COMPOSE_CMD=(docker compose)
        echo "Docker Compose is available: $(run_root docker compose version)"
        return 0
    fi

    if command -v docker-compose &>/dev/null; then
        COMPOSE_CMD=(docker-compose)
        echo "Docker Compose (standalone) is available: $(docker-compose --version)"
        return 0
    fi

    echo "Docker Compose plugin not found. Installing docker-compose-plugin..."
    install_packages docker-compose-plugin

    if run_root docker compose version &>/dev/null; then
        COMPOSE_CMD=(docker compose)
        echo "Docker Compose installed: $(run_root docker compose version)"
    else
        echo "Error: Failed to install Docker Compose." >&2
        exit 1
    fi
}

ensure_user_in_docker_group() {
    DOCKER_GROUP_ADDED=0
    run_root groupadd -f docker

    if [[ "${TARGET_USER}" == "root" ]]; then
        echo "Running as root; root already has Docker daemon access."
        return 0
    fi

    if id -nG "${TARGET_USER}" | grep -qw docker; then
        echo "User '${TARGET_USER}' is already in the 'docker' group."
    else
        echo "Adding user '${TARGET_USER}' to the 'docker' group..."
        run_root usermod -aG docker "${TARGET_USER}"
        DOCKER_GROUP_ADDED=1
    fi
}

run_compose() {
    if docker info &>/dev/null; then
        "${COMPOSE_CMD[@]}" "$@"
    else
        run_root "${COMPOSE_CMD[@]}" "$@"
    fi
}

install_docker_mode() {
    echo ""
    echo "=== Installing Resource Maintainer with Docker ==="

    ensure_docker_installed
    ensure_docker_compose_installed
    ensure_user_in_docker_group

    # Stop existing systemd service if running to avoid duplicate resource usage
    if command -v systemctl &>/dev/null && run_root systemctl is-active --quiet "${SERVICE_NAME}" 2>/dev/null; then
        echo "Stopping existing systemd '${SERVICE_NAME}' service to avoid duplicates..."
        run_root systemctl stop "${SERVICE_NAME}"
        run_root systemctl disable "${SERVICE_NAME}"
    fi

    echo "Building and starting Docker container with docker-compose.yml..."
    cd "${SCRIPT_DIR}"
    run_compose up -d --build

    sleep 2
    echo ""
    echo "Docker installation complete. Container status:"
    run_compose ps

    echo ""
    echo "Useful commands:"
    echo "  View logs:    ./view_log.sh   (or: docker compose logs -f)"
    echo "  Restart:      docker compose restart"
    echo "  Stop:         docker compose down"
    echo "  Edit config:  ${SCRIPT_DIR}/cpu_maintainer.conf (then restart container)"

    if [[ "${DOCKER_GROUP_ADDED}" -eq 1 ]]; then
        echo ""
        echo "NOTE: User '${TARGET_USER}' was added to the 'docker' group."
        echo "      Log out and log back in (or run 'newgrp docker') to use docker without sudo."
    fi
}

ensure_python_and_pip_installed() {
    local need_install=0

    if ! command -v python3 &>/dev/null; then
        echo "Python3 not found."
        need_install=1
    else
        echo "Python3 found: $(python3 --version)"
    fi

    if ! command -v pip3 &>/dev/null && ! python3 -m pip --version &>/dev/null; then
        echo "pip3 not found."
        need_install=1
    else
        echo "pip is available."
    fi

    if ! python3 -c "import venv, ensurepip" &>/dev/null; then
        echo "python3-venv (ensurepip) not found."
        need_install=1
    else
        echo "python3 venv module is available."
    fi

    if [[ "${need_install}" -eq 1 ]]; then
        echo "Installing Python3, pip, and venv..."
        if command -v apt-get &>/dev/null; then
            install_packages python3 python3-pip python3-venv
        else
            install_packages python3 python3-pip
        fi
    fi
}

install_systemd_mode() {
    echo ""
    echo "=== Installing Resource Maintainer with Systemd ==="

    ensure_python_and_pip_installed

    # Stop Docker container if running to avoid duplicate resource usage
    if command -v docker &>/dev/null && run_root docker ps -q -f "name=^/${SERVICE_NAME}$" | grep -q .; then
        echo "Stopping existing Docker container '${SERVICE_NAME}' to avoid duplicates..."
        run_root docker stop "${SERVICE_NAME}" >/dev/null
    fi

    echo "Creating Python virtual environment at ${VENV_DIR}..."
    run_root python3 -m venv "${VENV_DIR}"

    echo "Installing Python dependencies (psutil) inside virtual environment..."
    run_root "${VENV_DIR}/bin/pip" install --upgrade pip
    if [[ -f "${SCRIPT_DIR}/requirements.txt" ]]; then
        run_root "${VENV_DIR}/bin/pip" install -r "${SCRIPT_DIR}/requirements.txt"
    else
        run_root "${VENV_DIR}/bin/pip" install psutil
    fi

    echo "Copying script and configuration files to /root..."
    run_root cp "${SCRIPT_DIR}/cpu_maintainer.py" /root/cpu_maintainer.py
    run_root cp "${SCRIPT_DIR}/cpu_maintainer.conf" /root/cpu_maintainer.conf
    run_root chmod +x /root/cpu_maintainer.py

    SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
    echo "Creating systemd service file at ${SERVICE_FILE}..."
    run_root tee "${SERVICE_FILE}" >/dev/null <<EOL
[Unit]
Description=CPU and RAM Resource Maintainer
After=network.target

[Service]
ExecStart=${VENV_DIR}/bin/python3 /root/cpu_maintainer.py
Environment=PYTHONUNBUFFERED=1
Environment=CONFIG_FILE=/root/cpu_maintainer.conf
Environment=LOG_FILE=/var/log/cpu_maintainer.log
Restart=always
RestartSec=5
User=root
WorkingDirectory=/root

[Install]
WantedBy=multi-user.target
EOL

    echo "Enabling and starting the ${SERVICE_NAME} service..."
    run_root systemctl daemon-reload
    run_root systemctl enable "${SERVICE_NAME}"
    run_root systemctl restart "${SERVICE_NAME}"

    sleep 2
    echo ""
    if run_root systemctl is-active --quiet "${SERVICE_NAME}"; then
        echo "Installation complete. Service is running:"
        run_root systemctl status --no-pager "${SERVICE_NAME}"
        echo ""
        echo "Useful commands:"
        echo "  View logs:    ./view_log.sh   (or: tail -f /var/log/cpu_maintainer.log)"
        echo "  Restart:      sudo systemctl restart ${SERVICE_NAME}"
        echo "  Stop:         sudo systemctl stop ${SERVICE_NAME}"
        echo "  Edit config:  /root/cpu_maintainer.conf (then restart service)"
    else
        echo "Error: ${SERVICE_NAME} service failed to start. Recent logs:" >&2
        run_root journalctl -u "${SERVICE_NAME}" -n 30 --no-pager >&2 || true
        exit 1
    fi
}

select_install_mode() {
    if [[ "${1:-}" == "--docker" ]]; then
        INSTALL_MODE="docker"
        return 0
    elif [[ "${1:-}" == "--systemd" ]]; then
        INSTALL_MODE="systemd"
        return 0
    elif [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
        echo "Usage: $0 [--docker | --systemd]"
        exit 0
    fi

    echo "=============================================="
    echo "  Oracle Cloud Resource Maintainer Installer"
    echo "=============================================="
    echo ""
    echo "Choose installation method:"
    echo "  1) Docker (Recommended)"
    echo "  2) Systemd (Direct on system)"
    echo ""

    while true; do
        read -r -p "Enter your choice [1-2] (default: 1): " choice
        case "${choice,,}" in
            ""|"1"|"docker")
                INSTALL_MODE="docker"
                break
                ;;
            "2"|"systemd")
                INSTALL_MODE="systemd"
                break
                ;;
            *)
                echo "Invalid option. Please enter 1 (Docker) or 2 (Systemd)."
                ;;
        esac
    done
}

select_install_mode "${1:-}"

if [[ "${INSTALL_MODE}" == "docker" ]]; then
    install_docker_mode
else
    install_systemd_mode
fi
