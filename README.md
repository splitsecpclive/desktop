# splitsecpclive-desktop

The player's side of [splitsecpclive](https://github.com/splitsecpclive/server):
a tray app that runs the relay to `splitsecpclive.went.tf`, so an unmodified
Split/Second goes online there.

The first start copies the app into your user folders, adds menu entries and
starts it with your computer; the tray menu can switch that off and quit.
`--stop` and `--uninstall` do what they say (for desktops without a tray).
Another server can be set in the settings file (`~/.config/splitsecpclive/settings`,
`%APPDATA%\splitsecpclive\settings` on Windows). The app switches to it as soon
as the file is saved; a game signed in at the time has to sign in again.

## Building

```sh
cargo build --release
```

The binary ends up at `target/release/splitsecpclive-desktop` (`.exe` on Windows).

The packet, crypto and relay code comes from
[`splitsecpclive-protocol`](https://github.com/splitsecpclive/server/tree/main/protocol),
pinned by a git tag in `Cargo.toml`.

## Committing

Conventional commit messages decide the version and changelog. After cloning,
once:

```sh
npm ci
./scripts/install-hooks.sh
```

The `commit-msg` hook runs commitlint on every message; CI checks it too. Write
`commit-msg: ...` to skip the hook for one commit (CI still checks it).

## Releases

Conventional commit messages decide the version. On `main`, release-please keeps
a release pull request up to date; merging it tags a version and attaches the
Windows and Linux builds to its release.
