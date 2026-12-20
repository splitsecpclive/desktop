# Windows packaging

The Desktop app workflow has two Windows artifacts:

- `splitsecpclive-windows-x86_64.exe`: the standalone executable, still usable on its own (its first start copies itself to `%LOCALAPPDATA%\splitsecpclive` and makes the shortcuts).
- `splitsecpclive-<version>-windows-x86_64-setup.exe`: the Inno Setup installer from `splitsecpclive.iss`, built on the `windows-x86_64` leg. It installs to the same `%LOCALAPPDATA%\splitsecpclive\splitsecpclive.exe` path and creates the same `splitsecpclive.lnk` shortcuts and `Run` value (`splitsecpclive`), so the app's first-run install is a no-op and both paths agree. It is per user, needs no admin rights, stops a running copy via `--stop` before overwriting, and leaves `%APPDATA%\splitsecpclive` (settings and log) on uninstall.

The winget manifest (`SplitSecPCLive.Desktop`) is updated by the `winget` job after a release with the setup.exe URL. It needs the `WINGET_TOKEN` secret: a classic PAT with the `public_repo` scope (wingetcreate does not support fine-grained tokens). Without it the job logs a notice and skips; the release is unaffected.

Windows artifacts are currently unsigned.
