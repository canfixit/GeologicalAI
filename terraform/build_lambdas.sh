#!/bin/bash
# Package Lambda functions as reproducible zip archives.
#
# Same source => byte-identical zip => stable source_code_hash, so Terraform only
# redeploys a function when its code actually changes, and the archive digest can be
# compared against the reviewed source. Achieved by fixing file mtimes, sorting
# entries and excluding extra attributes (-X).
set -euo pipefail
cd "$(dirname "$0")"

FIXED_MTIME="200001010000.00" # 2000-01-01 00:00 UTC

echo "Building Lambda functions..."
for fn in terrain-data insights analysis; do
  echo "Building ${fn} Lambda..."
  rm -f "lambda/${fn}.zip"
  (
    cd "lambda/${fn}"
    find . -type f -exec env TZ=UTC touch -t "$FIXED_MTIME" {} +
    find . -type f | LC_ALL=C sort | zip -X -q "../${fn}.zip" -@
  )
  sha256sum "lambda/${fn}.zip"
done

echo "All Lambda functions built successfully."
