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

GDB_PORT=3333
RESC_SCRIPT="${REPO_ROOT}/scripts/boot_sram.resc"
UART_LOG=""

usage() {
    cat <<EOF
Usage: $(basename "$0") [--port <port>] [--script <resc>] [--uart-log <path>]

Launches Renode headless with a GDB server attached to cpu0 and cpu1.
Emulation stays paused until a GDB client connects and issues 'continue'
(or 'start' is typed in the Renode monitor).

Options:
  --port <port>       TCP port for GDB server (default: 3333)
  --script <resc>     Renode script to load (default: scripts/boot_sram.resc)
  --uart-log <path>   Optional path to capture uart0 output
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --port)
            GDB_PORT="$2"
            shift 2
            ;;
        --script)
            RESC_SCRIPT="$2"
            shift 2
            ;;
        --uart-log)
            UART_LOG="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

RENODE_BIN="$(find_renode)"

if [[ ! -f "${RESC_SCRIPT}" ]]; then
    echo "Error: Renode script not found: ${RESC_SCRIPT}" >&2
    exit 1
fi

EXTRA_CMDS=""
if [[ -n "${UART_LOG}" ]]; then
    EXTRA_CMDS="uart0 CreateFileBackend @${UART_LOG} true;"
fi

echo "Starting A78-NPU-SoC GDB server on localhost:${GDB_PORT}"
echo "Script: ${RESC_SCRIPT}"
echo ""
echo "Connect with GNU GDB:"
echo "  aarch64-elf-gdb firmware/build/boot.elf -ex \"target remote localhost:${GDB_PORT}\""
echo ""
echo "Or with LLDB:"
echo "  lldb firmware/build/boot.elf -o \"gdb-remote localhost:${GDB_PORT}\""
echo ""

cd "${REPO_ROOT}"
exec "${RENODE_BIN}" --disable-gui --plain --console -e "
    \$gdb_port=${GDB_PORT};
    include @${RESC_SCRIPT};
    ${EXTRA_CMDS}
"
