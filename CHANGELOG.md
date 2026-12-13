# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-12-13

First public release.

### Added
- Automatic download of the latest Claude Desktop `.deb` from Anthropic's apt repository
  (version picked from the repository's `Packages` index).
- Verification chain before anything is converted:
  Anthropic's signing key (`key.asc`) -> detached signature of `Release` (`Release.gpg`)
  -> SHA256 of the `Packages` index -> SHA256 of the `.deb`.
  A clear success message is printed; any failure aborts the script.
- Optional pinning of the signing-key fingerprint via `EXPECTED_FPR`.
- Conversion with `alien` and automatic removal of the `/usr/bin` and `/usr/lib` directory
  entries from the generated spec file, which otherwise conflict with Fedora's `filesystem` package.
- Skip logic: if an RPM for the latest version already exists in `rpm-out/`, the script
  exits without downloading or rebuilding. Delete the file to force a rebuild.
- Finished RPM is copied to `rpm-out/` (configurable with `RPM_OUT_DIR`).
- `--help` and `--version` options.
- RPM packaging of the tool itself (`packaging/claude-desktop-rpm.spec`, `packaging/build-rpm.sh`):
  - `claude-desktop-rpm`: installs the command `claude-desktop-rpm` and pulls in every dependency
    the script needs (`alien`, `rpm-build`, `curl`, `gnupg2`, `fakeroot`, ...).
  - `claude-desktop-rpm-service` (optional): systemd service + daily timer that build new
    Claude Desktop RPMs in a restricted systemd sandbox, configuration in
    `/etc/sysconfig/claude-desktop-rpm`, and the helper `claude-desktop-rpm-install-latest`.
    Installing the built RPM automatically is off by default (`AUTO_INSTALL=no`).
    The timer is not enabled automatically.

### Fixed (during development of 1.0.0)
- The update service failed to unpack the `.deb` (`tar: ... Function not implemented`) because
  the sandbox option `RestrictSUIDSGID=yes` (also implied by `DynamicUser=yes`) was active,
  most likely because the package contains a setuid helper (`chrome-sandbox`). The service now
  runs as root in a restricted sandbox without that one option. Verified on Fedora:
  build and automatic installation work.
- Use the repository's real layout: plain `Packages` index and a detached `Release.gpg`
  (the repository has neither `InRelease` nor `Packages.xz`).
- `sed` expression for the spec patch used `/` as delimiter and failed on paths containing `/usr`;
  now uses `#`.
- Spec file is moved out of the build root, which removes the
  "Installed (but unpackaged) file(s) found" warning.
- RPM produced by `alien`'s spec ended up in the temporary work directory and was deleted
  on exit, leaving `rpm-out/` empty; it is now copied out before cleanup.

[1.0.0]: https://github.com/dietmarschnabel-code/claude-desktop-rpm/releases/tag/v1.0.0
