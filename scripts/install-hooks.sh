#!/bin/sh
# Point Git at this repository's hooks. Run once per clone, after `npm ci`.
set -eu
cd "$(dirname "$0")/.."
git config core.hooksPath .githooks
echo "Git hooks installed (.githooks). Run 'npm ci' once for commitlint."
