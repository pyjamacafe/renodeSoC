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
BOOT_IMG="${1:-${REPO_ROOT}/firmware/build/boot.elf}"

if [[ ! -f "${BOOT_IMG}" ]]; then
    echo "Boot image not found at ${BOOT_IMG}. Build firmware first with: make -C firmware" >&2
    exit 1
fi

UART_LOG="$(mktemp -t a78_npu_soc_uart.XXXXXX)"
cleanup() {
    rm -f "${UART_LOG}"
}
trap cleanup EXIT

cd "${REPO_ROOT}"

"${RENODE_BIN}" --disable-gui --plain --console -e "
    using sysbus;
    mach create \"A78-NPU-SoC\";
    machine LoadPlatformDescription @platform/a78_npu_soc.repl;
    uart0 CreateFileBackend @${UART_LOG} true;
    cpu1 IsHalted true;
    cpu0 IsHalted false;
    sysbus LoadELF @${BOOT_IMG};
    emulation RunFor \"00:00:00.5\";
    quit
" >/dev/null 2>&1

echo "--- UART0 OUTPUT ---"
cat "${UART_LOG}"
echo "--- END UART0 OUTPUT ---"

if grep -q "hello, world" "${UART_LOG}"; then
    echo "PASS: Observed 'hello, world' on uart0."
else
    echo "FAIL: Did not observe 'hello, world' on uart0." >&2
    exit 1
fi
