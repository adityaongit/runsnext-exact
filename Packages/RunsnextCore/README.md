# RunsnextCore

Portable Swift models, provider status normalization, workflow timing, production-branch matching, and repository grouping shared by runsnext clients. The package supports macOS 14+ and iOS 26+ and has no network or persistence dependencies.

## Provenance

The initial provider models and grouping behavior were adapted from an earlier macOS prototype (MIT License, copyright (c) 2025; full license notice preserved in [LICENSE](LICENSE)). This repository owns its independent copy; there is no runtime dependency on any other repository.

## Use and verification

Import `RunsnextCore` from a local Swift package dependency. `BuildStatus` and `VercelDeploymentStatus` normalize provider states. `RepositoryGrouper` accepts value snapshots of watched projects and provider activity and returns ordered repository cards with current deployment branches pinned.

Run `swift test --package-path Packages/RunsnextCore` from the repository root.
