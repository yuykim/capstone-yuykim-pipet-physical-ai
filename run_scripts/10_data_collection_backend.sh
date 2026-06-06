#!/usr/bin/env bash
set -euo pipefail

# Launch full data-collection backend (Indy7 + Mark7 + RealSense + collector)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

INDY_IP="${1:-192.168.1.10}"
MARK7_BY_ID="/dev/serial/by-id/usb-Arduino_LLC_Arduino_Micro-if00"
MARK7_PORT="${2:-${MARK7_BY_ID}}"
CAMERA_SETUP="${3:-overhead_rgb}"

if [[ ! -e "${MARK7_PORT}" && "${MARK7_PORT}" == "${MARK7_BY_ID}" ]]; then
  MARK7_PORT="$(compgen -G '/dev/ttyACM*' | sort | head -n 1 || true)"
fi
if [[ -z "${MARK7_PORT}" || ! -e "${MARK7_PORT}" ]]; then
  echo "[backend] ERROR: Mark7 serial device not found." >&2
  echo "[backend] Check: ls -l /dev/serial/by-id/ /dev/ttyACM*" >&2
  exit 1
fi

source "${SCRIPT_DIR}/00_env_ros.sh"
cd "${REPO_ROOT}"

echo "[backend] Indy7: ${INDY_IP}"
echo "[backend] Mark7: ${MARK7_PORT}"
echo "[backend] Camera setup: ${CAMERA_SETUP}"

exec ros2 launch pipet_bringup data_collection.launch.py \
  indy_ip:="${INDY_IP}" \
  mark7_port:="${MARK7_PORT}" \
  camera_setup:="${CAMERA_SETUP}"
