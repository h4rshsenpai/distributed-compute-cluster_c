#!/usr/bin/env bash
# Starts a small local cluster (1 scheduler, 2 workers), drives a client
# through a few jobs, then shuts everything down.
#
# Usage: ./examples/demo.sh            (run from anywhere)
#        sudo ./examples/demo.sh       (jobs run sandboxed as `nobody`)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=$ROOT/build
PORT=${PORT:-9000}
DISCOVERY_PORT=${DISCOVERY_PORT:-9998}
EX=$BUILD/examples

if [ ! -f "$BUILD/build.ninja" ]; then
    meson setup "$BUILD" "$ROOT"
fi
meson compile -C "$BUILD" >/dev/null

RUN=$(mktemp -d "${TMPDIR:-/tmp}/dcc-demo.XXXXXX")
PIDS=()

cleanup() {
    for pid in "${PIDS[@]}"; do
        kill "$pid" 2>/dev/null || true
    done
    wait 2>/dev/null || true
    rm -rf "$RUN/w1cache" "$RUN/w2cache"
    echo
    echo "Logs: $RUN/{scheduler,worker1,worker2}.log"
}
trap cleanup EXIT

echo "== starting scheduler (PRIORITY, port $PORT)"
"$BUILD/scheduler" "$PORT" PRIORITY -discovery-port "$DISCOVERY_PORT" \
    >"$RUN/scheduler.log" 2>&1 &
PIDS+=($!)
sleep 1

echo "== starting worker 1 (2 cores, 1024 MB) and worker 2 (4 cores, 2048 MB)"
DCC_CACHE_DIR=$RUN/w1cache "$BUILD/worker" 127.0.0.1 "$PORT" -cores 2 -ram 1024 \
    -discovery-port "$DISCOVERY_PORT" </dev/null >"$RUN/worker1.log" 2>&1 &
PIDS+=($!)
DCC_CACHE_DIR=$RUN/w2cache "$BUILD/worker" 127.0.0.1 "$PORT" -cores 4 -ram 2048 \
    -discovery-port "$DISCOVERY_PORT" </dev/null >"$RUN/worker2.log" 2>&1 &
PIDS+=($!)
sleep 2

# One command at a time, with pauses, so the output reads like a session.
client_script() {
    say() { echo "$1"; sleep "${2:-1}"; }
    say "nodes"
    say "submit $EX/hello  -cores 1 -ram 50 -time 10 -prio 2"
    say "submit $EX/medium -cores 2 -ram 50 -time 20 -prio 3"
    say "submit $EX/quick  -cores 1 -ram 50 -time 10 -prio 1"
    say "submit $EX/long   -cores 2 -ram 50 -time 60 -prio 2"
    say "submit $EX/quick  -cores 1 -ram 50 -time 10 -prio 2 -depends-on 2"
    say "submit $EX/segv   -cores 1 -ram 50 -time 10 -prio 2"
    say "submit $EX/spin   -cores 1 -ram 50 -time 60 -prio 3"
    say "nodes" 3
    say "status 4"
    say "logs 4" 8
    say "cancel 7" 2
    say "status 6"
    say "nodes"
    say "logs 1"
    say "quit"
}

echo "== client session"
client_script | "$BUILD/client" 127.0.0.1 "$PORT" -user demo -discovery-port "$DISCOVERY_PORT"
