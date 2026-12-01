#!/bin/bash
# bench/runtimes: stdlib shootout — carne vs node vs bun over identical fixtures.
# Each bench has 3 drivers (benches/<name>.{carne,node,bun}.js) that assert
# output equivalence first, then run fixed iterations. Timing is hyperfine
# wall-clock. Usage: ./run.sh (from this dir). Requires: hyperfine, node, bun.
set -e
RUNTIMES_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$RUNTIMES_DIR"
CARNE_BIN="$RUNTIMES_DIR/../../bin/carne"

command -v hyperfine >/dev/null 2>&1 || { echo "hyperfine required"; exit 1; }
command -v node >/dev/null 2>&1 || { echo "node required"; exit 1; }
command -v bun >/dev/null 2>&1 || { echo "bun required"; exit 1; }
[ -x "$CARNE_BIN" ] || { echo "carne binary missing: $CARNE_BIN"; exit 1; }
[ -d "$RUNTIMES_DIR/node_modules" ] || { echo "run npm install first (see README)"; exit 1; }

# All benches, string + bytes variants (17). Narrow temporarily to iterate.
BENCHMARKS="json_parse json_stringify yaml yaml_bytes toml toml_bytes xml xml_bytes csv csv_bytes markdown markdown_bytes crypto crypto_bytes uuid url bson bson_bytes"

bench_one() {
  local cmd="$1" file="$2"
  local RAW T
  RAW=$(hyperfine --warmup 2 --min-runs 3 --ignore-failure "$cmd $file" 2>&1) || true
  if echo "$RAW" | grep -q "Ignoring non-zero exit code"; then
    echo "CRASHED"
  else
    T=$(echo "$RAW" | grep "Time.*mean" | head -1 | sed 's/.*mean.*): *//;s/ *\[User.*//')
    if [ -z "$T" ]; then
      echo "FAILED"
    else
      echo "$T"
    fi
  fi
}

echo ""
echo "## Benchmark Results"
echo ""
echo "| Benchmark | carne | node | bun |"
echo "|-----------|-------|------|-----|"

for B in $BENCHMARKS; do
  echo "  $B..." >&2
  C=$(bench_one "$CARNE_BIN run" "$RUNTIMES_DIR/benches/$B.carne.js")
  N=$(bench_one "node" "$RUNTIMES_DIR/benches/$B.node.js")
  U=$(bench_one "bun" "$RUNTIMES_DIR/benches/$B.bun.js")
  echo "| $B | $C | $N | $U |"
done
