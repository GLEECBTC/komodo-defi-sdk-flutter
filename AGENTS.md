# Repository Guidelines for Agents

This repository is the Komodo DeFi SDK for Flutter. Its packages are in `packages/`, and Gleec Wallet vendors the repository as its `sdk/` submodule. `README.md` and `docs/` describe the packages and how to work on them.

## KDF is read-only

KDF, the Komodo DeFi Framework engine, belongs to the KDF team. Agents never write to a KDF repository: `GLEECBTC/kdf-internal`, `GLEECBTC/komodo-defi-framework` or `KomodoPlatform/komodo-defi-framework`.

- No pushes, branches, tags, pull requests, merges, reviews, comments, issues or CI runs there, whether by git, `gh`, the GitHub API, an MCP tool or a browser.
- Write KDF code only to debug a problem locally. Never commit it to a KDF branch or to any other repository, and never ship it in a build meant for others.
- Hand what you find to the maintainer you work for: the problem, the evidence and your local patch if you have one. The KDF team decides what changes in KDF.
- Reading KDF is fine, and so is building a downloaded copy locally for tests.
- SDK and Wallet code that uses KDF changes as usual. The `komodo_defi_framework` package is SDK code, and moving its KDF pin in `packages/komodo_defi_framework/app_build/build_config.json` to a build the KDF team published is an SDK change.
- If a task seems to need a change in KDF, stop and say what would have to change there.
