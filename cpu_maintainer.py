#!/usr/bin/env python3

import configparser
import logging
from logging.handlers import RotatingFileHandler
import os
import signal
import sys
import threading
import time
import psutil


def setup_logging():
    log_format = '%(asctime)s - %(levelname)s - %(message)s'
    formatter = logging.Formatter(log_format)

    root_logger = logging.getLogger()
    root_logger.setLevel(logging.INFO)
    root_logger.handlers.clear()

    stream_handler = logging.StreamHandler(sys.stdout)
    stream_handler.setFormatter(formatter)
    root_logger.addHandler(stream_handler)

    log_file = os.environ.get('LOG_FILE', '/var/log/cpu_maintainer.log')
    if log_file:
        try:
            log_dir = os.path.dirname(log_file)
            if log_dir:
                os.makedirs(log_dir, exist_ok=True)
            file_handler = RotatingFileHandler(
                log_file,
                maxBytes=10 * 1024 * 1024,
                backupCount=3,
            )
            file_handler.setFormatter(formatter)
            root_logger.addHandler(file_handler)
        except OSError as exc:
            root_logger.warning(
                "Could not open log file '%s' (%s); logging to stdout only.",
                log_file,
                exc,
            )


def resolve_config_path():
    env_config = os.environ.get('CONFIG_FILE')
    if env_config:
        return env_config

    default_path = '/root/cpu_maintainer.conf'
    if os.path.isfile(default_path):
        return default_path

    local_path = os.path.join(
        os.path.dirname(os.path.abspath(__file__)),
        'cpu_maintainer.conf',
    )
    return local_path


setup_logging()

CONFIG_FILE = resolve_config_path()
config = configparser.ConfigParser()
if not config.read(CONFIG_FILE):
    logging.error("Configuration file not found or unreadable: %s", CONFIG_FILE)
    sys.exit(1)

TARGET_CPU_MIN = int(config['CPU_SETTINGS']['TARGET_CPU_MIN'])  # Minimum CPU threshold
TARGET_CPU_MAX = int(config['CPU_SETTINGS']['TARGET_CPU_MAX'])  # Maximum CPU threshold
TARGET_RAM_USAGE = int(config['RAM_SETTINGS']['TARGET_RAM_USAGE'])  # Target RAM usage
CHECK_INTERVAL = int(config['SETTINGS']['CHECK_INTERVAL'])  # Interval in seconds

shutdown_event = threading.Event()


def handle_shutdown(signum, _frame):
    logging.info("Received signal %s. Shutting down Resource Maintainer...", signum)
    shutdown_event.set()


# Function to create adjustable CPU load
def create_cpu_load(stop_event):
    while not stop_event.is_set() and not shutdown_event.is_set():
        # Busy work with short sleep to control load
        for _ in range(1000000):
            if stop_event.is_set() or shutdown_event.is_set():
                break
        time.sleep(0.01)  # Adjust sleep duration to fine-tune CPU usage


# Function to create artificial RAM load
def create_ram_load(ram_blocks):
    block_size = 10 * 1024 * 1024  # Each block is 10MB
    target_bytes = (TARGET_RAM_USAGE / 100.0) * psutil.virtual_memory().total
    while not shutdown_event.is_set() and (len(ram_blocks) * block_size) < target_bytes:
        ram_blocks.append(bytearray(block_size))  # Allocate memory
        if shutdown_event.wait(0.1):
            break


# Monitor and manage CPU and RAM usage
def maintain_resources():
    cpu_threads = []
    ram_blocks = []
    stop_events = []

    logging.info("Resource Maintainer Started (config: %s)", CONFIG_FILE)

    try:
        while not shutdown_event.is_set():
            # CPU monitoring
            cpu_usage = psutil.cpu_percent(interval=1)
            logging.info("Current CPU Usage: %s%%", cpu_usage)

            if cpu_usage < TARGET_CPU_MIN and len(cpu_threads) < 5:  # Limit the number of threads
                logging.info("CPU usage below minimum. Adding CPU load...")
                stop_event = threading.Event()
                load_thread = threading.Thread(target=create_cpu_load, args=(stop_event,))
                load_thread.daemon = True
                load_thread.start()
                cpu_threads.append(load_thread)
                stop_events.append(stop_event)
            elif cpu_usage > TARGET_CPU_MAX and cpu_threads:
                logging.info("CPU usage above maximum. Reducing CPU load...")
                stop_event = stop_events.pop()
                stop_event.set()  # Stop the thread
                cpu_threads.pop()

            # RAM monitoring
            ram_usage = psutil.virtual_memory().percent
            logging.info("Current RAM Usage: %s%%", ram_usage)

            if ram_usage < TARGET_RAM_USAGE:
                logging.info("RAM usage below target. Adding RAM load...")
                create_ram_load(ram_blocks)
            elif ram_usage > TARGET_RAM_USAGE + 5:
                logging.info("RAM usage above target. Reducing RAM load...")
                if ram_blocks:
                    ram_blocks.pop()  # Deallocate some memory

            # Sleep before next check (interruptible on shutdown)
            shutdown_event.wait(CHECK_INTERVAL)
    finally:
        for stop_event in stop_events:
            stop_event.set()
        ram_blocks.clear()
        logging.info("Resource Maintainer Stopped.")


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, handle_shutdown)
    signal.signal(signal.SIGINT, handle_shutdown)
    logging.info("Starting Resource Maintainer...")
    maintain_resources()
