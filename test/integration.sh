#!/bin/bash
# Anomaly Detection's training uploads against a real esca-aiserverd.
#   test/integration.sh <esca-aiserverd build dir>
set -u
AI=$(cd "${1:?esca-aiserverd build dir}" && pwd)
APP=$(cd "$(dirname "$0")/.." && pwd)
if [ -z "${ESCA_IN_SESSION:-}" ]; then
    ESCA_IN_SESSION=1 exec dbus-run-session -- "$0" "$@"
fi
T=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; wait 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/etc/esca"
printf '[server]\nlisten = 127.0.0.1:18099\n[corpus]\ndir = %s/corpus\n' "$T" > "$T/etc/esca/aiserver.conf"
ESCA_CONFIG_ROOT=$T LD_LIBRARY_PATH=${AI_LIBS:-} "$AI/esca-aiserverd" --session > "$T/server.out" 2>&1 &
for _ in $(seq 100); do curl -s http://127.0.0.1:18099/v1/health >/dev/null 2>&1 && break; sleep 0.1; done
cd "$APP"
ESCA_AI_SERVER=http://127.0.0.1:18099 "${FLUTTER:-flutter}" test test/anomaly_test.dart --plain-name "real esca-aiserverd" 2>&1 | grep -vE "^\s*$" | tail -${ESCA_TAIL:-1}
