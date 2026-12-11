#!/usr/bin/env bash
# Testnet only. The runner's demo account is discarded; no secret is published.
set -Eeuo pipefail
trap 'echo "Deployment preflight failed at line $LINENO" >&2' ERR
umask 077
cd "$(dirname "$0")/.."
NODE_URL=https://aztec-testnet.drpc.org
EXPECTED_ROLLUP=0x1f435a7F2dA358caF887A470FAeEE7d5D5f4eFBA
ARTIFACT="$(pwd)/target/aura_lending-AuraLending.json"
test -s "$ARTIFACT"
jq -e '.aztec_version == "6.1.0"' "$ARTIFACT" >/dev/null || { echo 'Artifact version mismatch'; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
aztec get-node-info -n "$NODE_URL" --json > "$TMP/node.json"
jq '{nodeVersion,l1ChainId,rollupVersion,rollup:.l1ContractAddresses.rollup}' "$TMP/node.json"
jq -e --arg rollup "$EXPECTED_ROLLUP" '(.l1ChainId|tonumber)==11155111 and (.nodeVersion|startswith("6.")) and (.l1ContractAddresses.rollup|ascii_downcase)==($rollup|ascii_downcase)' "$TMP/node.json" >/dev/null || { echo 'Testnet identity mismatch; refusing to send'; exit 1; }
WALLET=(aztec-wallet --data-dir "$TMP/wallet" --node-url "$NODE_URL")
PAY=(--payment method=fpc-sponsored,fpc=contracts:SponsoredFPC)
ADMIN="${AURA_ADMIN_ADDRESS:-0x0000000000000000000000000000000000000000000000000000000000000000}"
[[ "$ADMIN" =~ ^0x[0-9a-fA-F]{64}$ ]] || { echo "Invalid admin address"; exit 1; }
"${WALLET[@]}" register-contract --alias sponsoredfpc contracts:SponsoredFPC SponsoredFPC --salt 0
# CLI account creation output can include secrets; discard it. Never print or upload it.
"${WALLET[@]}" create-account --type schnorr_initializerless --alias aura-deployer "${PAY[@]}" --json > "$TMP/account.json" 2> "$TMP/account.err" || { echo "Testnet account creation failed (private logs intentionally withheld)"; exit 1; }
"${WALLET[@]}" deploy --from accounts:aura-deployer "${PAY[@]}" --alias aura "$ARTIFACT" --args "$ADMIN" 2 --wait-for-status checkpointed --timeout 1200 --json > "$TMP/deploy.json"
ADDR="$(jq -er '.contract.address' "$TMP/deploy.json")"
HASH="$(jq -er '.hash' "$TMP/deploy.json")"
[[ "$ADDR" =~ ^0x[0-9a-fA-F]{64}$ && "$HASH" =~ ^0x[0-9a-fA-F]{64}$ ]] || { echo "Missing deployment receipt"; exit 1; }
# Seed the demo pool with on-chain faucet units and exercise a loan lifecycle.
"${WALLET[@]}" send faucet --contract-address contracts:aura --from accounts:aura-deployer "${PAY[@]}" --wait-for-status checkpointed
"${WALLET[@]}" send supply_liquidity --contract-address contracts:aura --from accounts:aura-deployer "${PAY[@]}" --args 500 --wait-for-status checkpointed
"${WALLET[@]}" send open_position --contract-address contracts:aura --from accounts:aura-deployer "${PAY[@]}" --args 100 100 0 1 --wait-for-status checkpointed
"${WALLET[@]}" send close_position --contract-address contracts:aura --from accounts:aura-deployer "${PAY[@]}" --args 1 100 115 --wait-for-status checkpointed
mkdir -p web/public
jq -n --arg address "$ADDR" --arg hash "$HASH" --arg admin "$ADMIN" --arg version "$(jq -r '.rollupVersion' "$TMP/node.json")" '{network:"aztec-testnet",address:$address,deploymentTx:$hash,admin:$admin,rollupVersion:$version}' > web/public/market.json
cp "$ARTIFACT" web/public/aura-artifact.json
echo "Verified deployment transaction: $HASH"
echo "Testnet contract: $ADDR"
