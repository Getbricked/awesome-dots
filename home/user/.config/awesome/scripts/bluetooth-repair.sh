#!/usr/bin/env bash
# Universal BlueZ pairing repair for devices with stale/mismatched link keys.
# Usage: bluetooth-repair.sh <MAC> [NAME]
# Works for speakers/headsets/devices that accept one active host and keep stale pairings.
set -u

MAC="${1:-}"
NAME="${2:-}"

if [ -z "$MAC" ] || ! [[ "$MAC" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]]; then
	echo "Usage: $0 <MAC> [NAME]" >&2
	exit 2
fi

MAC="${MAC^^}"
if [ -z "$NAME" ]; then
	NAME="$MAC"
fi

LOCK="/dev/shm/awesome-bluetooth-repair-$(id -u).lock"
if command -v flock >/dev/null 2>&1; then
	exec 9>"$LOCK" || {
		echo "ERROR: Could not create repair lock." >&2
		exit 1
	}
	if ! flock -n 9; then
		echo "ERROR: Another Bluetooth repair is already running." >&2
		exit 1
	fi
fi

if rfkill list bluetooth 2>/dev/null | grep -q "Soft blocked: yes"; then
	echo "STATUS: Unblocking Bluetooth..."
	if ! rfkill unblock bluetooth >/dev/null 2>&1; then
		echo "ERROR: Could not unblock Bluetooth (rfkill)." >&2
		exit 1
	fi
fi

for _ in 1 2 3; do
	bluetoothctl power on >/dev/null 2>&1 && break
	sleep 1
done

if ! bluetoothctl show 2>/dev/null | grep -q "Powered: yes"; then
	echo "ERROR: Could not power on Bluetooth." >&2
	exit 1
fi

bluetoothctl pairable on >/dev/null 2>&1 || true

echo "STATUS: Removing old pairing for $NAME..."
bluetoothctl remove "$MAC" >/dev/null 2>&1 || true

if [ -t 0 ]; then
	read -r -p "Put $NAME in pairing mode, then press Enter..." _ || true
fi

FOUND=0
for ATTEMPT in 1 2 3; do
	echo "STATUS: Scanning for $NAME ($ATTEMPT/3)..."
	timeout 15 bluetoothctl scan on >/dev/null 2>&1 || true
	if bluetoothctl devices 2>/dev/null | grep -qiF "$MAC"; then
		FOUND=1
		break
	fi
done

if [ "$FOUND" -ne 1 ]; then
	echo "ERROR: $NAME not found. Put it in pairing mode and try again." >&2
	exit 1
fi

echo "STATUS: Pairing with $NAME..."
PAIR_LOG="$(
	timeout 35 bluetoothctl 2>&1 <<EOF
agent on
default-agent
pair $MAC
trust $MAC
connect $MAC
EOF
)"
PAIR_RC=$?

for _ in {1..10}; do
	if bluetoothctl info "$MAC" 2>/dev/null | grep -q "Connected: yes"; then
		echo "OK: $NAME connected."
		exit 0
	fi
	sleep 1
done

FAIL_LINE="$(
	printf '%s\n' "$PAIR_LOG" |
		sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g' |
		grep -Ei 'Failed|Error|Authentication|agent|not available|timed out' |
		tail -n 1 |
		tr -d '\r'
)"

if [ -n "$FAIL_LINE" ]; then
	echo "ERROR: $NAME did not connect. $FAIL_LINE" >&2
elif [ "$PAIR_RC" -eq 124 ]; then
	echo "ERROR: Pairing timed out for $NAME." >&2
else
	echo "ERROR: $NAME paired but not connected. Check the device and try again." >&2
fi
exit 1
