# SDK 0.10.0 release checklist

## Initial candidate — 2 December 2026

- [x] Start the release branch from SDK `dev` `489fafc86665dd7bd041038b85a345bc6c5bfad1`
  with the published SDK 0.9.0 main commit as an ancestor. The reconciliation
  preserves the SDK `dev` tree before release metadata edits.
- [x] Prepare package versions, companion dependency constraints, changelogs
  and the [migration guide](RELEASE_0.10.0.md).
- [x] Keep the preview SDK paired with the wallet's preview KDF and frozen
  catalog. Record hosted and local validation on the draft SDK RC PR.
- [ ] Run the consolidated Flutter package suites and wallet integration
  preview against the exact SDK RC commit. Retain the enforced lockfile and
  build inputs with the check results.

## Official input carry and qualification

- [ ] Confirm the official KDF release contains Solana and production LI.FI
  for EVM, BTC and TRON. Match source and all seven archive checksums against
  release metadata and mirror bytes. Confirm native and WASM version markers
  and relevant lifecycle tests. [KDF #35](https://github.com/GLEECBTC/kdf-internal/pull/35) · [KDF #49](https://github.com/GLEECBTC/kdf-internal/pull/49)
- [x] Freeze the generated catalog at `b4e3fbfb0d3071a3045ef6bd7d45af6569d5955e`
  in both SDK manifests. Verified wallet-only SOL and USDC-SOL, Devnet asset
  nodes and trade metadata, with build-time updates disabled and runtime
  updates enabled. [SDK #463](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/463)
- [ ] Rebuild the frozen catalog with the official KDF and verify the installed
  native and served browser assets, seed nodes and icons before publication.
- [ ] Update canonical JSON and reference YAML together. Squash the reviewed
  changes into `dev`, carry them into the release branch through a merge PR,
  and rerun the consolidated suites and matched wallet integration tests.
- [ ] Confirm production Solana limits and routed funding, payout and recovery
  on the repinned build. Record unsupported operations and device or funded
  checks separately from simulated test results.
- [ ] After review, promote the SDK via the [Gitflow merge](GITFLOW_BRANCHING.md),
  verify the main tree and package version, and tag
  `komodo_defi_sdk-v0.10.0` at that accepted commit. Publish GitHub release
  notes as a full-workspace distribution.
- [ ] Repin the wallet to accepted SDK main, carry the app change into the
  wallet release, and qualify that exact app and SDK combination.
