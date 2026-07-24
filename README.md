# Capsule

<p align="center">
  <img src="Resources/Brand/CapsuleLogo.svg" width="220" alt="Capsule logo">
</p>

Capsule is a native, local-first macOS workspace for servers and containers. It keeps host health, remote commands, an interactive SSH terminal, remote Docker/Compose, and the local Apple `container` runtime in one explicit operational context.

## Features

- Manage hosts with encrypted credentials and known-host verification.
- Inspect remote health, run commands, and use an interactive SSH terminal.
- Read and mutate remote Docker and Compose resources over SSH without exposing the Docker TCP API.
- Manage local Apple `container` system state, containers, images, volumes, networks, and registries.
- Keep secrets local and separate runtime truth from stale or last-known state.
- Use English or Simplified Chinese in light, dark, or system appearance.
- Check and install signed updates through Sparkle and GitHub Releases.

## Requirements

- macOS 15 or later.
- Network access to the servers you manage.
- Optional Apple [`container`](https://github.com/apple/container) installation for local runtime features.

## Install

1. Download `Capsule-v*.dmg` from [GitHub Releases](https://github.com/0xnxxh/Capsule/releases).
2. Open the DMG and drag `Capsule.app` into `Applications`.
3. Because the current release is not notarized with an Apple Developer ID, run this once after installing:

```sh
xattr -cr /Applications/Capsule.app
```

4. Open Capsule from `Applications`.

## Updates

Choose `Check for Updates…` from the Capsule application menu. Sparkle reads the appcast from GitHub Releases and verifies each update with Capsule's embedded EdDSA public key before installation.

## Security

Capsule stores host metadata and its encrypted credential vault locally. It does not run a backend service, expose Docker over TCP, or persist terminal transcripts. Registry credentials remain owned by the Apple CLI Keychain and are handed to the child process only through one-time standard input.

See [the security policy](docs/security/00-security-policy.md) for the complete trust and secret boundaries.

## Build from Source

```sh
scripts/build.sh
scripts/test.sh
scripts/verify.sh
```

Create and verify a local release:

```sh
scripts/package-dmg.sh
scripts/generate-appcast.sh
scripts/release-check.sh
```

Release signing requires the local, ignored `sparkle_private_key`. Generate it once with `scripts/generate-sparkle-keys.sh`; commit only `sparkle_public_ed_key.txt` and the matching public key in `Resources/Info.plist`.

Detailed engineering and verification documentation starts at [docs/README.md](docs/README.md).

## License

No license is currently granted. All rights are reserved unless a license is added later.
