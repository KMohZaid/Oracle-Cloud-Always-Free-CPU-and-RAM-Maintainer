# Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer

This script ensures your Oracle Cloud Always Free instance maintains a minimum CPU and RAM usage to avoid deactivation due to inactivity.

## 🔗 Table of Contents

- [📍 Overview](#-overview)
- [👾 Features](#-features)
- [📁 Project Structure](#-project-structure)
- [🚀 Getting Started](#-getting-started)
  - [☑️ Prerequisites](#️-prerequisites)
  - [⚙️ Automatic Installation](#️-automatic-installation)
  - [🐳 Docker Compose Installation](#-docker-compose-installation)
  - [🧩 Manual Installation (with venv)](#-manual-installation-with-venv)
  - [📄 Viewing Logs](#-viewing-logs)
  - [🗑️ Uninstallation](#️-uninstallation)
  - [🔧 Configuration & How It Works](#-configuration--how-it-works)
- [🔰 Contributing](#-contributing)
- [🎗 License](#-license)

---

## 📍 Overview

The **Oracle Cloud Always Free CPU and RAM Maintainer** is a lightweight utility designed to help users maintain their Always Free Oracle Cloud VPS by ensuring consistent resource usage. Oracle requires a minimum level of CPU and RAM utilization to keep Always Free instances active, and this project automates the process via **Docker (Recommended)** or **systemd**.

---

## 👾 Features

- Keeps CPU usage above the configured minimum threshold (default: `21%–40%` in `cpu_maintainer.conf`).
- Maintains RAM usage around the configured target (default: `21%` in `cpu_maintainer.conf`).
- Interactive installer supporting:
  - **Docker (Recommended):** automatically installs Docker & Docker Compose if missing, adds your user to the `docker` group, and starts the container via `docker-compose.yml`.
  - **Systemd (Direct on system):** automatically installs `python3`, `python3-pip`, and `python3-venv`, creates an isolated Python virtual environment (`venv`), installs `psutil`, and configures a `systemd` service.

---

## 📁 Project Structure

```sh
Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer/
├── Dockerfile
├── LICENSE
├── README.md
├── cpu_maintainer.conf
├── cpu_maintainer.py
├── docker-compose.yml
├── install.sh
├── requirements.txt
├── uninstall.sh
└── view_log.sh
```

---

## 🚀 Getting Started

### ☑️ Prerequisites

- A Linux VPS (e.g., Ubuntu, Debian, or Oracle Linux on ARM64 or AMD64).
- `sudo` privileges (or `root` access) for automatic dependency and service setup.

---

### ⚙️ Automatic Installation

1. Clone the repository:
   ```sh
   git clone https://github.com/KMohZaid/Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer
   cd Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer
   ```

2. Run the interactive installer:
   ```sh
   chmod +x install.sh view_log.sh
   ./install.sh
   ```

3. Choose your preferred installation method when prompted:
   - **`1) Docker (Recommended)`** — Installs Docker and Docker Compose (if not already installed), ensures your user is in the `docker` group, builds the image from `Dockerfile`, and launches the container with `docker-compose.yml`.
   - **`2) Systemd (Direct on system)`** — Installs `python3`, `python3-pip`, and `python3-venv`, creates a virtual environment at `/root/cpu_maintainer_venv`, installs `psutil`, and enables the `cpu_maintainer` systemd service.

   You can also pass `--docker` or `--systemd` to skip the interactive prompt:
   ```sh
   ./install.sh --docker
   # or
   ./install.sh --systemd
   ```

---

### 🐳 Docker Compose Installation

If you already have Docker and Docker Compose installed and want to run the container directly:

```sh
docker compose up -d --build
```

Useful Docker commands:
```sh
docker compose ps          # Check container status
docker compose logs -f     # Follow live logs
docker compose restart     # Apply changes after editing cpu_maintainer.conf
docker compose down        # Stop and remove the container
```

> **Note:** If `./install.sh` added your user to the `docker` group for the first time, log out and log back in (or run `newgrp docker`) before running `docker` commands without `sudo`.

---

### 🧩 Manual Installation (with venv)

Modern Ubuntu (24.04+) and Debian (12+) systems enforce [PEP 668](https://peps.python.org/pep-0668/) (`externally-managed-environment`), so Python packages should be installed inside a virtual environment (`venv`).

1. Install Python 3, `pip`, and `venv`:
   ```sh
   sudo apt update
   sudo apt install -y python3 python3-pip python3-venv
   ```

2. Create and activate a virtual environment, then install `psutil`:
   ```sh
   python3 -m venv venv
   source venv/bin/activate
   pip install --upgrade pip
   pip install -r requirements.txt
   ```

3. Run the script manually:
   ```sh
   CONFIG_FILE=./cpu_maintainer.conf python3 cpu_maintainer.py
   ```

4. Stop the script with `Ctrl+C`, or if running in the background:
   ```sh
   ps aux | grep cpu_maintainer.py
   kill <PID>
   ```

---

### 📄 Viewing Logs

Use the helper script (works automatically for both Docker and systemd installs):
```sh
./view_log.sh
```

Or check logs directly:
- **Docker:** `docker compose logs -f`
- **Systemd:** `tail -f /var/log/cpu_maintainer.log` or `sudo systemctl status cpu_maintainer`

---

### 🗑️ Uninstallation

Run the interactive uninstaller, which detects running/installed systemd and Docker setups and asks which one to remove (defaults to **Systemd**):

```sh
chmod +x uninstall.sh
./uninstall.sh
```

You can also pass a flag to skip the prompt:
```sh
./uninstall.sh --systemd
./uninstall.sh --docker
./uninstall.sh --both
```

---

### 🔧 Configuration & How It Works

Edit `cpu_maintainer.conf` to customize thresholds and check interval:

```ini
[CPU_SETTINGS]
TARGET_CPU_MIN = 21
TARGET_CPU_MAX = 40

[RAM_SETTINGS]
TARGET_RAM_USAGE = 21

[SETTINGS]
CHECK_INTERVAL = 5
```

- **CPU Usage Monitoring:** Dynamically spawns worker threads when CPU usage falls below `TARGET_CPU_MIN` and stops them when usage exceeds `TARGET_CPU_MAX`.
- **RAM Usage Simulation:** Allocates memory blocks to maintain `TARGET_RAM_USAGE` and releases blocks when usage exceeds `TARGET_RAM_USAGE + 5`.
- **Applying config changes:**
  - **Docker:** edit `./cpu_maintainer.conf` and run `docker compose restart`.
  - **Systemd:** edit `/root/cpu_maintainer.conf` and run `sudo systemctl restart cpu_maintainer`.

---

## 🔰 Contributing

- **💬 [Join the Discussions](https://github.com/KMohZaid/Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer/discussions)**: Share your insights, provide feedback, or ask questions.
- **🐛 [Report Issues](https://github.com/KMohZaid/Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer/issues)**: Submit bugs found or log feature requests for the `Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer` project.
- **💡 [Submit Pull Requests](https://github.com/KMohZaid/Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer/pulls)**: Review open PRs, and submit your own PRs.

---

## 🎗 License

This project is protected under the [GPL-3.0 license](https://github.com/KMohZaid/Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer/blob/main/LICENSE). For more details, refer to the [LICENSE](https://github.com/KMohZaid/Oracle-Cloud-Always-Free-CPU-and-RAM-Maintainer/blob/main/LICENSE) file.
