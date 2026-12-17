#!/usr/bin/env bash
# Testnet only. The runner's demo account is discarded; no secret is published.
set -Eeuo pipefail
trap 'echo "Deployment preflight failed at line $LINENO" >&2' ERR
umask 077
cd "$(dirname "$0")/.."
SPONSOR_CONFIG=web/src/sponsor.json
NODE_URL="$(jq -er '.nodeUrl' "$SPONSOR_CONFIG")"
SPONSOR="$(jq -er '.address' "$SPONSOR_CONFIG")"
SPONSOR_ARTIFACT="$(pwd)/web/node_modules/aura-testnet-sponsor-artifact/artifacts/sponsored_fpc_contract-SponsoredFPC.json"
test -s "$SPONSOR_ARTIFACT"
ARTIFACT="$(pwd)/target/aura_lending-AuraLending.json"
test -s "$ARTIFACT"
jq -e '.aztec_version == "6.1.0"' "$ARTIFACT" >/dev/null || { echo 'Artifact version mismatch'; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
node web/check-sponsor.mjs
ADDR="${AURA_EXISTING_MARKET:?Set the verified testnet market address to resume without redeploying}"
HASH="${AURA_EXISTING_DEPLOY_TX:?Set the verified deployment transaction hash}"
[[ "$ADDR" =~ ^0x[0-9a-fA-F]{64}$ && "$HASH" =~ ^0x[0-9a-fA-F]{64}$ ]] || { echo "Invalid existing market address or receipt"; exit 1; }
node web/check-market.mjs "$ADDR" "$HASH" "$ARTIFACT"
WALLET=(aztec-wallet --data-dir "$TMP/wallet" --node-url "$NODE_URL")
PAY=(--payment method=fpc-sponsored,fpc=$SPONSOR)
ADMIN="${AURA_ADMIN_ADDRESS:-0x0000000000000000000000000000000000000000000000000000000000000000}"
[[ "$ADMIN" =~ ^0x[0-9a-fA-F]{64}$ ]] || { echo "Invalid admin address"; exit 1; }
"${WALLET[@]}" register-contract --alias sponsoredfpc "$SPONSOR" "$SPONSOR_ARTIFACT"
# CLI account creation output can include secrets; discard it. Never print or upload it.
"${WALLET[@]}" create-account --type schnorr_initializerless --alias aura-smoke "${PAY[@]}" --json > "$TMP/account.json" 2> "$TMP/account.err" || { echo "Testnet account creation failed (private logs intentionally withheld)"; exit 1; }
"${WALLET[@]}" register-contract --alias aura "$ADDR" "$ARTIFACT"
# Seed the demo pool with on-chain faucet units and exercise a loan lifecycle.
"${WALLET[@]}" send faucet --contract-address contracts:aura --from accounts:aura-smoke "${PAY[@]}" --wait-for-status checkpointed
"${WALLET[@]}" send supply_liquidity --contract-address contracts:aura --from accounts:aura-smoke "${PAY[@]}" --args 500 --wait-for-status checkpointed
"${WALLET[@]}" send open_position --contract-address contracts:aura --from accounts:aura-smoke "${PAY[@]}" --args 100 100 0 1 --wait-for-status checkpointed
"${WALLET[@]}" send close_position --contract-address contracts:aura --from accounts:aura-smoke "${PAY[@]}" --args 1 100 115 --wait-for-status checkpointed
mkdir -p web/public
jq -n --arg address "$ADDR" --arg hash "$HASH" --arg admin "$ADMIN" --arg version "$(jq -er '.rollupVersion' "$SPONSOR_CONFIG")" '{network:"aztec-testnet",address:$address,deploymentTx:$hash,admin:$admin,rollupVersion:$version}' > web/public/market.json
cp "$ARTIFACT" web/public/aura-artifact.json
echo "Verified deployment transaction: $HASH"
echo "Testnet contract: $ADDR"
