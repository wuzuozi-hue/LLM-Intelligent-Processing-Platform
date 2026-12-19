#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sudo -n docker run --rm --network none -v "$PWD:/project" -w /project --entrypoint bash chat2data-local:builder build-all.sh
sudo -n docker run --rm --network none -v "$PWD:/project:ro" -w /project --entrypoint bash chat2data-local:builder tests/mail_probe.sh
printf '*\n!bin/\n!bin/*Service\n' > .dockerignore
sudo -n docker build --network none -f dockerfile.full -t chat2data-local:source .
