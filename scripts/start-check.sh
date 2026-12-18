#!/usr/bin/env bash
# B1 acceptance check: the real compositor main starts on the headless backend
# with no clients, publishes a Wayland socket, stays up until SIGTERM, and
# exits 0 without leaving a coredump.
#
# Usage:
#   alr build
#   scripts/start-check.sh
#
# Exit status: 0 only if every assertion passed.

set -u -o pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
COMPOSITOR="$REPO/bin/iris_wm"

failures=0

pass() { printf 'ok:   %s\n' "$1"; }
fail() { printf 'FAIL: %s\n' "$1"; failures=$((failures + 1)); }

if [ ! -x "$COMPOSITOR" ]; then
	echo "FAIL: $COMPOSITOR not built (run: alr build)"
	exit 1
fi

# Scratch runtime dir. Wayland refuses socket paths longer than 108 bytes, so
# this is deliberately short, and it is never the developer's real one.
SCRATCH="$(mktemp -d /tmp/iris-start-XXXXXX)"
RUNTIME="$SCRATCH/r"
mkdir -p "$RUNTIME"
chmod 700 "$RUNTIME"
LOG="$SCRATCH/iris_wm.log"

COREDUMPS_BEFORE=$(coredumpctl list --no-pager 2>/dev/null | grep -c iris_wm)

cleanup() {
	if [ -n "${WM_PID:-}" ] && kill -0 "$WM_PID" 2>/dev/null; then
		kill -TERM "$WM_PID" 2>/dev/null
		wait "$WM_PID" 2>/dev/null
	fi
	rm -rf "$SCRATCH"
}
trap cleanup EXIT

WLR_BACKENDS=headless XDG_RUNTIME_DIR="$RUNTIME" \
	XDG_CONFIG_HOME="$SCRATCH/config" HOME="$SCRATCH/home" \
	"$COMPOSITOR" >"$LOG" 2>&1 &
WM_PID=$!

SOCKET=""
for _ in $(seq 1 50); do
	SOCKET=$(sed -n 's/^WAYLAND_DISPLAY=//p' "$LOG" 2>/dev/null | head -1)
	[ -n "$SOCKET" ] && break
	kill -0 "$WM_PID" 2>/dev/null || break
	sleep 0.1
done

if [ -n "$SOCKET" ]; then
	pass "compositor published socket $SOCKET"
else
	fail "compositor published a wayland socket"
fi

if kill -0 "$WM_PID" 2>/dev/null; then
	pass "compositor stays up with no clients"
else
	fail "compositor exited before SIGTERM"
fi

if [ -n "$SOCKET" ]; then
	INFO=$(XDG_RUNTIME_DIR="$RUNTIME" WAYLAND_DISPLAY="$SOCKET" \
		timeout 10 wayland-info 2>&1)
	INFO_STATUS=$?
	if [ $INFO_STATUS -eq 0 ]; then
		pass "a client connected and was answered"
	else
		fail "a client connected and was answered (wayland-info exit $INFO_STATUS)"
	fi
	if printf '%s\n' "$INFO" | grep "interface: 'wl_shm'" >/dev/null; then
		pass "wl_shm global is present"
	else
		fail "wl_shm global is present"
	fi
fi

kill -TERM "$WM_PID" 2>/dev/null
wait "$WM_PID"
EXIT_STATUS=$?
WM_PID=""

if [ $EXIT_STATUS -eq 0 ]; then
	pass "clean shutdown on SIGTERM (exit 0)"
else
	fail "shutdown exit status $EXIT_STATUS"
fi

sleep 0.5
COREDUMPS_AFTER=$(coredumpctl list --no-pager 2>/dev/null | grep -c iris_wm)
if [ "$COREDUMPS_AFTER" = "$COREDUMPS_BEFORE" ]; then
	pass "no coredump produced"
else
	fail "coredump count went from $COREDUMPS_BEFORE to $COREDUMPS_AFTER"
fi

echo
if [ $failures -eq 0 ]; then
	echo "RESULT: PASS"
	exit 0
fi
echo "RESULT: FAIL ($failures failing checks)"
echo "--- compositor output ---"
cat "$LOG"
exit 1
