#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

if ! command -v forge >/dev/null 2>&1; then
  echo "ERROR: forge not found. Run: curl -L https://foundry.paradigm.xyz | bash && foundryup" >&2
  exit 1
fi

if [ ! -d lib/forge-std/src ]; then
  echo ">> Fetching forge-std into lib/forge-std"
  mkdir -p lib
  git clone --depth 1 https://github.com/foundry-rs/forge-std.git lib/forge-std
fi

echo ">> forge build"
forge build

echo ">> forge test"
forge test -vv

echo ">> Deploying StonkPulse to Base Sepolia with cast account 'burner'"
LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

forge create src/StonkPulse.sol:StonkPulse \
  --rpc-url base_sepolia \
  --account burner \
  --broadcast 2>&1 | tee "$LOG"

ADDR="$(grep -Eo 'Deployed to: 0x[0-9a-fA-F]{40}' "$LOG" | awk '{print $3}' | tail -n1 || true)"

if [ -z "$ADDR" ]; then
  echo "ERROR: could not find deployed address in forge output." >&2
  exit 1
fi

echo "$ADDR" > .deployed-address

echo ""
echo "=============================================="
echo " StonkPulse deployed to: $ADDR"
echo " Explorer: https://sepolia.basescan.org/address/$ADDR"
echo " Saved to: .deployed-address"
echo "=============================================="
