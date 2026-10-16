# BuildNotifierCore

Portable Swift models, provider status normalization, workflow timing, production-branch matching, and repository grouping shared by Build Notifier clients. The package supports macOS 14+ and iOS 26+ and has no network or persistence dependencies.

## Provenance

The original provider models and grouping behavior were extracted from [anuj-delta/build-notifier-mac](https://github.com/anuj-delta/build-notifier-mac), commit [`13104890ca18600f4e2d284e1a876e38f048cff9`](https://github.com/anuj-delta/build-notifier-mac/commit/13104890ca18600f4e2d284e1a876e38f048cff9) (version 1.13.3). The original repository distributes this code under the MIT License, copyright (c) 2025. Its full license notice is preserved in [LICENSE](LICENSE).

The extraction adds public initializers and properties, moves the pure repository-grouping methods out of the macOS app state, and adds package tests. macOS window management, provider networking, notifications, and preference storage are excluded. This repository owns its independent copy; there is no runtime dependency on the macOS repository.

## Use and verification

Import `BuildNotifierCore` from a local Swift package dependency. `BuildStatus` and `VercelDeploymentStatus` normalize provider states. `RepositoryGrouper` accepts value snapshots of watched projects and provider activity and returns ordered repository cards with current deployment branches pinned.

Run `swift test --package-path Packages/BuildNotifierCore` from the repository root.
