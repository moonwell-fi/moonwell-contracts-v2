#!/usr/bin/env bash
#
# Generate a Safe batch (Ethereum mainnet) that bridges xWELL from Ethereum to
# Base through the WormholeBridgeAdapter:
#
#   1. xWELL.approve(WORMHOLE_BRIDGE_ADAPTER_PROXY, amount)
#   2. WormholeBridgeAdapter.bridge(30, amount, to)   value = bridgeCost(30)
#
# Output: a JSON file ready to import in the Safe Transaction Builder, plus the
# raw `to` / `value` / `data` of each transaction.
#
# Usage:
#   ETH_RPC_URL=<rpc> ./script/safe-bridge-xwell-eth-to-base.sh <SAFE> <AMOUNT_WELL> <TO_ON_BASE> [out.json]
#
# Example (1,000 WELL):
#   ./script/safe-bridge-xwell-eth-to-base.sh 0xSafe 1000 0xRecipientOnBase
#
# IMPORTANT: the adapter requires msg.value == bridgeCost(30) EXACTLY at
# execution time. The quote is read when this script runs; if gas prices move
# before the Safe executes, tx 2 reverts with
# "WormholeBridge: cost not equal to quote". Generate, sign and execute in one
# go; on revert, re-run the script and update only tx 2's value.
#
# Addresses are read from chains/1.json (xWELL_PROXY, WORMHOLE_BRIDGE_ADAPTER_PROXY).
# 30 is Base's Wormhole chain id (not the EVM chain id 8453).

set -euo pipefail

SAFE="${1:?SAFE address on Ethereum}"
AMOUNT_WELL="${2:?amount in WELL, e.g. 1000 or 1000.5}"
TO="${3:?recipient address on Base}"
OUT="${4:-safe-bridge-xwell-$(date +%Y%m%d-%H%M%S).json}"
RPC="${ETH_RPC_URL:?set ETH_RPC_URL}"

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
addr() {
  python3 -c "import json,sys; print(next(x['addr'] for x in json.load(open(sys.argv[1])) if x['name']==sys.argv[2]))" \
    "$REPO_ROOT/chains/1.json" "$1"
}
first() { awk '{print $1}'; }
ge() { python3 -c "import sys; sys.exit(0 if int(sys.argv[1]) >= int(sys.argv[2]) else 1)" "$1" "$2"; }

XWELL=$(addr xWELL_PROXY)
ADAPTER=$(addr WORMHOLE_BRIDGE_ADAPTER_PROXY)
BASE_WH=30

[ "$(cast chain-id --rpc-url "$RPC")" = "1" ] || { echo "ETH_RPC_URL is not Ethereum mainnet"; exit 1; }

AMOUNT=$(cast to-wei "$AMOUNT_WELL" ether)
COST=$(cast call "$ADAPTER" 'bridgeCost(uint16)(uint256)' $BASE_WH --rpc-url "$RPC" | first)
TARGET=$(cast call "$ADAPTER" 'targetAddress(uint16)(address)' $BASE_WH --rpc-url "$RPC")
PAUSED=$(cast call "$XWELL" 'paused()(bool)' --rpc-url "$RPC")
LIMIT=$(cast call "$XWELL" 'buffer(address)(uint256)' "$ADAPTER" --rpc-url "$RPC" | first)
BAL=$(cast call "$XWELL" 'balanceOf(address)(uint256)' "$SAFE" --rpc-url "$RPC" | first)
ETHBAL=$(cast balance "$SAFE" --rpc-url "$RPC")

[ "$PAUSED" = "false" ] || { echo "xWELL is paused"; exit 1; }
[ "$TARGET" != "0x0000000000000000000000000000000000000000" ] || { echo "no Base route on the adapter"; exit 1; }
[ "$COST" != "0" ] || { echo "bridgeCost(30) returned 0: quote unavailable"; exit 1; }
ge "$LIMIT" "$AMOUNT" || { echo "amount is above the adapter's available burn limit"; exit 1; }

APPROVE=$(cast calldata 'approve(address,uint256)' "$ADAPTER" "$AMOUNT")
BRIDGE=$(cast calldata 'bridge(uint256,uint256,address)' $BASE_WH "$AMOUNT" "$TO")

cat > "$OUT" <<JSON
{
  "version": "1.0",
  "chainId": "1",
  "createdAt": $(($(date +%s) * 1000)),
  "meta": {
    "name": "Bridge $AMOUNT_WELL WELL Ethereum -> Base",
    "description": "approve + WormholeBridgeAdapter.bridge(30, $AMOUNT, $TO) value=$COST wei",
    "txBuilderVersion": "1.16.5",
    "createdFromSafeAddress": "$SAFE",
    "createdFromOwnerAddress": "",
    "checksum": ""
  },
  "transactions": [
    { "to": "$XWELL", "value": "0", "data": "$APPROVE", "contractMethod": null, "contractInputsValues": null },
    { "to": "$ADAPTER", "value": "$COST", "data": "$BRIDGE", "contractMethod": null, "contractInputsValues": null }
  ]
}
JSON

echo "Safe (Ethereum)     : $SAFE"
echo "Recipient (Base)    : $TO"
echo "Amount              : $AMOUNT_WELL WELL ($AMOUNT)"
echo "Safe xWELL balance  : $(cast from-wei "$BAL") WELL"
echo "Safe ETH balance    : $(cast from-wei "$ETHBAL") ETH"
echo "Adapter burn limit  : $(cast from-wei "$LIMIT") WELL"
echo "bridgeCost(30)      : $COST wei ($(cast from-wei "$COST") ETH)"
ge "$BAL" "$AMOUNT" || echo "WARNING: Safe holds less xWELL than the amount"
ge "$ETHBAL" "$COST" || echo "WARNING: Safe holds less ETH than bridgeCost"
echo
echo "tx1 to=$XWELL value=0"
echo "    data=$APPROVE"
echo "tx2 to=$ADAPTER value=$COST"
echo "    data=$BRIDGE"
echo
echo "Safe Transaction Builder JSON: $OUT"
