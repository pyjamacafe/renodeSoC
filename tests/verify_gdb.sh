#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

find_renode() {
    if command -v renode >/dev/null 2>&1; then
        command -v renode
        return 0
    fi
    local candidates=(
        "${HOME}/.local/opt/renode/Renode.app/Contents/MacOS/renode"
        "/Applications/Renode.app/Contents/MacOS/renode"
    )
    for c in "${candidates[@]}"; do
        if [[ -x "${c}" ]]; then
            echo "${c}"
            return 0
        fi
    done
    echo "Error: Renode binary not found in PATH or standard macOS locations." >&2
    return 1
}

RENODE_BIN="$(find_renode)"
GDB_BIN="${GDB_BIN:-aarch64-elf-gdb}"
GDB_PORT="${GDB_PORT:-3333}"
BOOT_ELF="${REPO_ROOT}/firmware/build/boot.elf"

if ! command -v "${GDB_BIN}" >/dev/null 2>&1; then
    echo "Error: ${GDB_BIN} not found in PATH." >&2
    exit 1
fi

if [[ ! -f "${BOOT_ELF}" ]]; then
    echo "Error: ${BOOT_ELF} not found. Run 'make -C firmware' first." >&2
    exit 1
fi

UART_LOG="$(mktemp -t a78_npu_soc_gdb_uart.XXXXXX)"
RENODE_LOG="$(mktemp -t a78_npu_soc_gdb_renode.XXXXXX)"
GDB_OUT="$(mktemp -t a78_npu_soc_gdb_out.XXXXXX)"
RENODE_PID=""

cleanup() {
    if [[ -n "${RENODE_PID}" ]] && kill -0 "${RENODE_PID}" >/dev/null 2>&1; then
        kill "${RENODE_PID}" >/dev/null 2>&1 || true
        wait "${RENODE_PID}" >/dev/null 2>&1 || true
    fi
    rm -f "${UART_LOG}" "${RENODE_LOG}" "${GDB_OUT}"
}
trap cleanup EXIT

cd "${REPO_ROOT}"

# Start Renode headless with GDB server attached to cpu0 and cpu1.
# Use a FIFO/sleep keepalive on stdin so --console doesn't exit immediately on EOF.
"${RENODE_BIN}" --disable-gui --plain -P -1 -e "
    using sysbus;
    mach create \"A78-NPU-SoC\";
    machine LoadPlatformDescription @platform/a78_npu_soc.repl;
    uart0 CreateFileBackend @${UART_LOG} true;
    cpu1 IsHalted true;
    cpu0 IsHalted false;
    sysbus LoadELF @${BOOT_ELF};
    machine StartGdbServer ${GDB_PORT};
" >"${RENODE_LOG}" 2>&1 &
RENODE_PID=$!

# Wait for Renode log to confirm the GDB server is listening (do NOT probe TCP
# directly, as closing a bare TCP connection can disrupt the GDB stub handshake).
python3 - "${RENODE_LOG}" "${GDB_PORT}" <<'PY'
import sys, time
log_path, port = sys.argv[1], sys.argv[2]
needle = f"GDB server with all CPUs started on port :{port}"
deadline = time.time() + 15.0
while time.time() < deadline:
    try:
        with open(log_path, "r", errors="replace") as f:
            if needle in f.read():
                sys.exit(0)
    except OSError:
        pass
    time.sleep(0.1)
print(f"Timed out waiting for GDB server log message for port {port}", file=sys.stderr)
sys.exit(1)
PY

echo "Connected GDB server on port ${GDB_PORT}; running batch verification..."

"${GDB_BIN}" -q -batch "${BOOT_ELF}" \
    -ex "set confirm off" \
    -ex "set pagination off" \
    -ex "target remote localhost:${GDB_PORT}" \
    -ex "info threads" \
    -ex "info registers pc sp" \
    -ex "break boot_main" \
    -ex "continue" \
    -ex "info registers pc sp" \
    -ex "break halt" \
    -ex "continue" \
    -ex "info registers pc" \
    -ex "detach" \
    -ex "quit" >"${GDB_OUT}" 2>&1

echo "=== GDB OUTPUT ==="
cat "${GDB_OUT}"
echo "=== UART0 OUTPUT ==="
cat "${UART_LOG}"
echo "=================="

FAIL=0

grep -q "cpu0" "${GDB_OUT}" || { echo "FAIL: cpu0 missing from info threads" >&2; FAIL=1; }
grep -q "cpu1" "${GDB_OUT}" || { echo "FAIL: cpu1 missing from info threads" >&2; FAIL=1; }
grep -qE "pc[[:space:]]+0x0[[:space:]]" "${GDB_OUT}" || { echo "FAIL: Initial PC is not 0x0" >&2; FAIL=1; }
grep -q "hit Breakpoint 1, boot_main" "${GDB_OUT}" || { echo "FAIL: Did not hit breakpoint at boot_main" >&2; FAIL=1; }
grep -qE "hit Breakpoint 2,.*start\.S:29" "${GDB_OUT}" || { echo "FAIL: Did not hit breakpoint at halt (start.S:29)" >&2; FAIL=1; }
grep -qE "pc[[:space:]]+0x30[[:space:]]" "${GDB_OUT}" || { echo "FAIL: Final halt PC is not 0x30" >&2; FAIL=1; }
grep -q "hello, world" "${UART_LOG}" || { echo "FAIL: Did not observe 'hello, world' on uart0" >&2; FAIL=1; }

if [[ "${FAIL}" -ne 0 ]]; then
    echo "--- RENODE LOG ---" >&2
    cat "${RENODE_LOG}" >&2
    exit 1
fi

echo "PASS: GDB multi-core attach, breakpoints (boot_main, halt), and UART0 'hello, world' verified."
