#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

compose=(docker compose --progress quiet -f compose.local.yml)
start=(up -d --no-build --wait --wait-timeout 180)
providers=(ai database excel notify user)
provider_names=(AIService DatabaseService ExcelParserService NotifyService UserService)

wait_for_registry() {
    local expected=$1 remaining=$2 registry service present pending
    shift 2
    while (( remaining-- > 0 )); do
        if registry=$("${compose[@]}" exec -T dev-etcd etcdctl get --prefix / --keys-only 2>/dev/null); then
            pending=()
            for service in "$@"; do
                present=absent
                if grep -q "^/$service/" <<< "$registry"; then present=present; fi
                if [[ "$present" != "$expected" ]]; then pending+=("$service"); fi
            done
            if (( ${#pending[@]} == 0 )); then return 0; fi
        fi
        sleep 2
    done
    printf 'Failed waiting for etcd registrations to be %s: %s\n' "$expected" "$*" >&2
    return 1
}

"${compose[@]}" "${start[@]}" dev-mysql dev-redis dev-etcd dev-storage
"${compose[@]}" stop gateway file "${providers[@]}"
# Preserve the SDK SQLite conversation store when Compose recreates AIService.
if [[ ! -f state/ai/chatDB.db ]]; then
    mkdir -p state/ai
    chmod 700 state/ai
    old_ai=$("${compose[@]}" ps --all --quiet ai)
    if [[ -n "$old_ai" ]]; then
        docker cp "$old_ai:/home/chat2Data/chatDB.db" state/ai/chatDB.db.next
    else
        cp bin/chatDB.db state/ai/chatDB.db.next
    fi
    chmod 600 state/ai/chatDB.db.next
    mv state/ai/chatDB.db.next state/ai/chatDB.db
fi
# Expiring registrations from the old containers must not remove a new
# channel for the same address after a service has restarted.
wait_for_registry absent 20 "${provider_names[@]}" FileService

"${compose[@]}" "${start[@]}" "${providers[@]}"
wait_for_registry present 20 "${provider_names[@]}"
"${compose[@]}" "${start[@]}" file
wait_for_registry present 20 FileService
"${compose[@]}" "${start[@]}" gateway

for ((attempt = 0; attempt < 15; attempt++)); do
    if reply=$("${compose[@]}" exec -T gateway curl -fsS --max-time 3 \
        -H 'Content-Type: application/json' \
        -d '{"requestId":"startup-ready","nickname":"Chat2DataStartupProbe"}' \
        http://127.0.0.1:8000/api/user/valid/nickname 2>/dev/null) \
        && grep -Eq '"errorCode"[[:space:]]*:[[:space:]]*0([^0-9]|$)' <<< "$reply"; then
        exit 0
    fi
    sleep 2
done
echo 'Gateway is running but the user service did not respond.' >&2
exit 1
