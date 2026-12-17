# AURA on Aztec v6.1.0 — experimental port

This isolated workspace preserves the original Solidity/Zama demo and its frontend. The Aztec contract is a revised version of the supplied Claude draft, informed by the official Aztec skill and its B2 example. **Not compiled, tested, audited or deployed. Do not use real assets.**

## Design
- Private internal cAURA/aUSD balances, using Owned<BalanceSet>.
- Public pool, price, debt, collateral and tier; position identifiers derive from the owner's app-siloed key and a fresh counter. This is pseudonymous public bookkeeping, not fully private lending. Reusing an identifier is rejected, including after closure.
- Self-selected collateral tiers: Bronze 15%/130%/110%, Silver 10%/150%/120%, Gold 5%/180%/140% (flat fee/minimum collateral/liquidation ratio). Fees round up to a whole demo unit.
- Admin-controlled price, bounded positive values, unrestricted demo faucet, irreversible pool donations, full repayment and full collateral seizure on liquidation. No real token, LP withdrawal, private credit credential, wallet UI or Oxide integration. Underwater positions may be economically impossible to liquidate. Do not represent these as production mechanics.
- Privacy depends on wallet scopes, self-note delivery and transaction metadata; separate-wallet tests are required before claiming confidentiality. Public calls reveal amounts and permit correlation. No post-quantum claim.

## Build
Install official Aztec CLI for 6.1.0 (see [toolchain instructions](https://github.com/AztecProtocol/aztec-skill/blob/main/skills/aztec-v6/references/full-skill.md#194-toolchain-installing-pinning-and-compiling)). Use Node 24. From this directory:
```sh
aztec-up install 6.1.0
aztec --version
make check
make build
```
The build removes only this workspace's target directory and uses the real Aztec compiler. Never publish a force-Brillig debug artifact.

## Release blockers
1. Compile and fix any API/type errors against pinned sources.
2. Run TXE contract tests: faucet, liquidity, all tiers, undercollateralization, insufficient pool, repayment, cross-owner closure denial, direct public helper denial, duplicate ID, liquidation and atomic rollback.
3. Run two independent wallets/PXEs with real proof verification to validate privacy and transaction effects; validate note recovery.
4. Add wallet integration and a dedicated Aztec frontend mode (do not reuse EVM addresses or ABI).
5. Replace demo assets, admin price and tier selection with a reviewed economic design before real assets; add private credit credentials if required.
6. Evaluate Oxide/TEE separately against the threat model; no quantum-resistant guarantee is implied.

Sources: [Aztec skill](https://github.com/AztecProtocol/aztec-skill/tree/0638bf6ce5ffeb24d3218ed927188d11da3c3c4c), [B2 position identifier example](https://github.com/AztecProtocol/aztec-skill/tree/0638bf6ce5ffeb24d3218ed927188d11da3c3c4c/checks/claims/B2-note-held-position-id), [Aztec v6.1.0](https://github.com/aztec-labs-eng/aztec-node/tree/v6.1.0).
