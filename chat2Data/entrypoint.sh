#!/bin/bash
set -euo pipefail

cd /home/chat2Data
: "${BIN_NAME:?BIN_NAME is required}"
: "${LISTEN_PORT:?LISTEN_PORT is required}"
: "${SVC_SERVICE_NAME:?SVC_SERVICE_NAME is required}"
: "${SVC_SERVICE_ADDR:?SVC_SERVICE_ADDR is required}"

envsubst < "${CONF_NAME:-chat2DataT.conf}" > chat2Data.conf
exec "./${BIN_NAME##*/}"
