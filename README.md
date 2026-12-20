# claude-desktop-rpm

A small, auditable shell script that builds an **RPM of Claude Desktop** for Fedora (and other
RPM-based distributions) from Anthropic's official Debian package, plus an optional RPM package
that installs the script system-wide and can keep your Claude Desktop RPM up to date.

Anthropic publishes Claude Desktop for Linux as a `.deb` / apt repository only. This project
downloads the latest official `.deb`, **cryptographically verifies it**, and converts it to an RPM
with [`alien`](https://sourceforge.net/projects/alien-pkg-convert/) — including the one fix
`alien` needs to produce an RPM that actually installs on Fedora.

> **Unofficial.** This project is not affiliated with or endorsed by Anthropic. It contains only
> a conversion script; the Claude Desktop software itself is downloaded from Anthropic's own
> servers and remains subject to Anthropic's terms.

## What it does

1. Downloads Anthropic's signing key (`key.asc`) and shows its fingerprint
   (optionally pinned, see below).
2. Downloads the repository's `Release` file and verifies its detached signature (`Release.gpg`).
3. Downloads the `Packages` index and checks its SHA256 against the signed `Release` file.
4. Picks the latest `claude-desktop` version from the index.
5. **Skips the build if an RPM for that version is already in `rpm-out/`.**
6. Downloads the `.deb` and checks its SHA256 against the verified index.
   On success it prints `VERIFICATION SUCCESSFUL`; on any failure the script aborts.
7. Converts the package with `alien`, removes the `/usr/bin` and `/usr/lib` directory entries
   from the generated spec file, and builds the RPM.
8. Copies the finished RPM to `rpm-out/`.

### Why the spec patch?

`alien` lists `/usr/bin` and `/usr/lib` as directories owned by the package. On Fedora these
belong to the `filesystem` package, so installation fails with:

```
file /usr/bin from install of claude-desktop-... conflicts with file from package filesystem-...
file /usr/lib from install of claude-desktop-... conflicts with file from package filesystem-...
```

The script removes exactly those two directory entries (files below them stay in the package).

## Option A: run the script directly

Requirements: an RPM-based distribution (developed on Fedora), x86_64, and

```bash
sudo dnf install alien rpm-build curl gnupg2 fakeroot
```

(`fakeroot` is only needed when you don't run as root.)

```bash
git clone https://github.com/dietmarschnabel-code/claude-desktop-rpm.git
cd claude-desktop-rpm
./deb2rpm-claude.sh
sudo dnf install ./rpm-out/claude-desktop-*.rpm
```

The RPM is written to `rpm-out/` in the directory you run the script from
(or to `$RPM_OUT_DIR` if set).

## Option B: install the tool as an RPM

**Download:** every release on the
[Releases page](https://github.com/dietmarschnabel-code/claude-desktop-rpm/releases) has the
ready-built packages (built automatically by GitHub Actions, unsigned, with a `SHA256SUMS` file):

```bash
sudo dnf install ./claude-desktop-rpm-[0-9]*.noarch.rpm
sudo dnf install ./claude-desktop-rpm-service-*.noarch.rpm     # optional, see "Automatic updates"
```

**Or build them yourself.**

The package `claude-desktop-rpm` installs the script as the command `claude-desktop-rpm` and
declares all runtime dependencies, so `dnf` installs `alien`, `rpm-build`, `curl`, `gnupg2`,
`fakeroot` and friends for you.

Build the packages (needs `rpm-build` and `systemd-rpm-macros`):

```bash
sudo dnf install rpm-build systemd-rpm-macros
./packaging/build-rpm.sh
```

Install them:

```bash
sudo dnf install build/rpmbuild/RPMS/noarch/claude-desktop-rpm-1.*.rpm
# optional, see "Automatic updates" below:
sudo dnf install build/rpmbuild/RPMS/noarch/claude-desktop-rpm-service-1.*.rpm
```

Then, from any directory:

```bash
claude-desktop-rpm                      # builds ./rpm-out/claude-desktop-<version>.rpm
sudo dnf install ./rpm-out/claude-desktop-*.rpm
```

## Automatic updates (optional)

The subpackage `claude-desktop-rpm-service` ships a systemd service and a daily timer.
Nothing is enabled automatically. To turn it on:

```bash
sudo systemctl enable --now claude-desktop-rpm-update.timer
```

The timer fires 5 minutes after every boot and once a day while the machine is running
(a suspended laptop catches up when it wakes). A check that finds nothing new only downloads
a few small metadata files. What happens then:

- The service runs `claude-desktop-rpm` as root inside a restricted systemd sandbox
  (read-only system, no access to `/home`, private `/tmp`; the only writable place is its
  state directory). It does not run as an unprivileged throw-away user (`DynamicUser=yes`)
  because that implies `RestrictSUIDSGID=yes`, which makes unpacking the `.deb` fail
  (most likely because the package contains a setuid helper, `chrome-sandbox`).
- New RPMs are stored in `/var/lib/claude-desktop-rpm/rpm-out/` (about 200 MB per version).
  If the latest version was already built, the run ends right after checking the repository.
- By default **nothing is installed**. Install the newest built RPM yourself with:

  ```bash
  sudo claude-desktop-rpm-install-latest
  ```

  It only installs when the built RPM is newer than the installed `claude-desktop`.

### Fully automatic installation

Edit `/etc/sysconfig/claude-desktop-rpm` and set

```
AUTO_INSTALL=yes
```

After each successful build the service then runs `dnf install` as root. Only enable this if you
are comfortable with root installing a package converted from Anthropic's `.deb` (its maintainer
scripts become RPM scriptlets, `alien --scripts`). Pinning the key fingerprint is strongly
recommended in that case:

```
EXPECTED_FPR=<40-character-fingerprint>
```

### Useful commands

```bash
sudo systemctl start claude-desktop-rpm-update.service   # run once now
journalctl -u claude-desktop-rpm-update.service          # see what happened
systemctl list-timers claude-desktop-rpm-update.timer    # next run
sudo ls /var/lib/claude-desktop-rpm/rpm-out/             # built RPMs
```

Old RPMs are not deleted automatically; remove them from the output directory when you like.

## Pinning the signing key

On the first run the script prints the fingerprint of Anthropic's signing key. Compare it with
the fingerprint published by Anthropic and pin it for later runs:

```bash
EXPECTED_FPR=<40-character-fingerprint> ./deb2rpm-claude.sh
```

Without pinning, the checks prove that the files match what the server published, but they cannot
protect against a compromised server. The script prints a warning in that case.

## Updating manually

Just run the script again. If a newer version is available it is built; if you already have
the latest version, the script says so and exits:

```
An RPM for version 19.9903.1 already exists in .../rpm-out:
Nothing to do. To force a rebuild, remove the file(s) above and run this script again.
```

To force a rebuild of the same version, delete the RPM from `rpm-out/` and run the script again.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `missing tool: ...` | Install the tool, see the requirements above (or use Option B). |
| `Release signature INVALID` | Metadata was altered or the key is wrong. The script aborts on purpose. |
| `... hash mismatch` | Corrupt or tampered download. The script aborts on purpose; try again later. |
| `could not download ...` (404) | Anthropic may have changed the repository layout. Please open an issue. |
| `Could not resolve host` / exit status 75 | No network (yet). The script retries each download briefly; the service tries again every 5 minutes. |
| alien complains about file ownership | Install `fakeroot` or run the script as root. |
| Service fails in the sandbox | Check `journalctl -u claude-desktop-rpm-update.service`; please open an issue with the output. |

## Limitations

- Only x86_64 is supported at the moment (arm64 is untested).
- The produced RPM is unsigned and there is no repository; updates are built locally.
- Claude Desktop for Linux is itself a beta product; behavior may change.

## Contributing

Issues and pull requests are welcome. Please keep the script dependency-light and make sure
`bash -n deb2rpm-claude.sh` (and ideally `shellcheck`) passes.

## Releasing (maintainers)

1. Bump the version in `deb2rpm-claude.sh` (`SCRIPT_VERSION`) and `packaging/claude-desktop-rpm.spec`
   (`Version:` and `%changelog`), and add a section to `CHANGELOG.md`.
2. Commit, then `git tag vX.Y.Z && git push && git push --tags`.
3. The workflow in `.github/workflows/release.yml` builds the RPMs in a Fedora container, checks that
   tag, spec and script versions agree, and creates the GitHub release with the RPMs, the
   checksums and the matching changelog section. Do not create the release by hand.

## Acknowledgements

This tool was created in collaboration with [Claude](https://claude.ai), Anthropic's AI assistant,
using the Claude web app. Claude helped design and write the conversion script, the verification
chain, the RPM packaging and the documentation. The script was developed iteratively and tested by
the author on Fedora; bugs found along the way (see the [changelog](CHANGELOG.md)) were fixed together.

## Author

dietmarschnabel-code — dschnabel64<at>gmail.com

## License

[MIT](LICENSE)
