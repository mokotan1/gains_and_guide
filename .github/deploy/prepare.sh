#!/usr/bin/env bash
set -euo pipefail

python3 verify.py site "${DIGEST:?missing web artifact digest}"
npm ci --ignore-scripts --no-audit --no-fund
./node_modules/.bin/cf deploy ./site --dry-run --no-provision --message "$GITHUB_SHA"
python3 verify.py .cloudflare/output/v1/workers/default "$DIGEST" --worker
