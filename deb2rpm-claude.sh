#!/usr/bin/env bash
# deb2rpm-claude.sh 1.0.1
# Download the latest Claude Desktop .deb from Anthropic's apt repository,
# verify it cryptographically, and convert it to an RPM (Fedora/RHEL).
#
# Optional environment variables:
#   EXPECTED_FPR  pin Anthropic's signing-key fingerprint (40 hex chars, no spaces)
#   RPM_OUT_DIR   directory for the finished RPM (default: ./rpm-out)
set -euo pipefail

SCRIPT_VERSION="1.0.1"

usage() {
  cat <<'USAGE'
Usage: claude-desktop-rpm [--help | --version]

Downloads the latest Claude Desktop .deb from Anthropic's apt repository,
verifies it (signing key, signed Release file, SHA256 hashes) and converts it
to an RPM. Skips the build if an RPM for that version already exists.

Environment:
  EXPECTED_FPR  pin Anthropic's signing-key fingerprint (40 hex chars)
  RPM_OUT_DIR   output directory (default: ./rpm-out)

Exit status: 0 = done or nothing to do, 75 = network problem (try again later),
anything else = error.
USAGE
}

case "${1:-}" in
  -V|--version) echo "claude-desktop-rpm $SCRIPT_VERSION"; exit 0 ;;
  -h|--help)    usage; exit 0 ;;
  "")           ;;
  *)            echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
esac

BASE="https://downloads.claude.ai/claude-desktop"
REPO="$BASE/apt/stable"
SUITE="stable"; COMP="main"; ARCH="amd64"
EXPECTED_FPR="${EXPECTED_FPR:-}"

die()  { echo "ERROR: $*" >&2; exit 1; }
# Exit status 75 (EX_TEMPFAIL) means "network problem, try again later";
# the systemd service retries on exactly this status.
die_net() { echo "ERROR: $*" >&2; exit 75; }
info() { echo "==> $*"; }
fetch() { curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors "$@"; }

for t in curl gpg alien rpmbuild sha256sum awk sed sort; do
  command -v "$t" >/dev/null || die "missing tool: $t"
done

OUTDIR="${RPM_OUT_DIR:-$PWD/rpm-out}"
case "$OUTDIR" in /*) ;; *) OUTDIR="$PWD/$OUTDIR" ;; esac
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"

export GNUPGHOME="$WORK/gnupg"
mkdir -m 700 "$GNUPGHOME"

# 1. Fetch and check Anthropic's signing key
info "Downloading signing key"
fetch "$BASE/key.asc" -o key.asc || die_net "could not download key.asc"
gpg --batch --quiet --import key.asc 2>/dev/null || die "key.asc is not valid OpenPGP data"
FPR="$(gpg --batch --with-colons --fingerprint | awk -F: '/^fpr:/{print $10; exit}')"
[ -n "$FPR" ] || die "could not read key fingerprint"
info "Key fingerprint: $FPR"
if [ -n "$EXPECTED_FPR" ]; then
  [ "$FPR" = "$EXPECTED_FPR" ] || die "key fingerprint mismatch (expected $EXPECTED_FPR)"
  info "Key fingerprint matches pinned value"
else
  echo "WARNING: no EXPECTED_FPR set, trusting the key as downloaded." >&2
fi

# 2. Verify the signed repository metadata (detached signature)
info "Verifying repository metadata signature"
fetch "$REPO/dists/$SUITE/Release"     -o Release     || die_net "could not download Release"
fetch "$REPO/dists/$SUITE/Release.gpg" -o Release.gpg || die_net "could not download Release.gpg"
gpg --batch --verify Release.gpg Release 2>/dev/null || die "Release signature INVALID, aborting"
info "Release signature OK"

# 3. Get the Packages index and check its hash against the signed Release file
IDX_PATH="$COMP/binary-$ARCH/Packages"
IDX_SHA="$(awk -v p="$IDX_PATH" '$3==p && length($1)==64 {print $1; exit}' Release)"
[ -n "$IDX_SHA" ] || die "$IDX_PATH is not listed in the signed Release file"
fetch "$REPO/dists/$SUITE/$IDX_PATH" -o Packages \
  || die_net "could not download $REPO/dists/$SUITE/$IDX_PATH"
echo "$IDX_SHA  Packages" | sha256sum -c --quiet - || die "Packages index hash mismatch, aborting"
info "Packages index hash OK"

# 4. Pick the latest claude-desktop version
read -r VERSION FILENAME DEB_SHA < <(
  awk 'BEGIN{RS=""; FS="\n"}
       { pkg=ver=fn=sha=""
         for(i=1;i<=NF;i++){
           if($i ~ /^Package: /)       pkg=substr($i,10)
           else if($i ~ /^Version: /)  ver=substr($i,10)
           else if($i ~ /^Filename: /) fn=substr($i,11)
           else if($i ~ /^SHA256: /)   sha=substr($i,9)
         }
         if(pkg=="claude-desktop") print ver, fn, sha }' Packages | sort -V | tail -n1
)
[ -n "${VERSION:-}" ] || die "claude-desktop not found in Packages index"
DEB="$(basename "$FILENAME")"
info "Latest version: $VERSION ($DEB)"

# 4b. Skip if an RPM for this version has already been built
UPSTREAM="${VERSION#*:}"      # strip epoch
UPSTREAM="${UPSTREAM%-*}"     # strip Debian revision, if any
if compgen -G "$OUTDIR/claude-desktop-$UPSTREAM-*.rpm" >/dev/null; then
  info "An RPM for version $VERSION already exists in $OUTDIR:"
  ls -l "$OUTDIR"/claude-desktop-"$UPSTREAM"-*.rpm
  echo "Nothing to do. To force a rebuild, remove the file(s) above and run this script again."
  exit 0
fi

# 5. Download the .deb and verify its hash (taken from the verified Packages index)
fetch "$REPO/$FILENAME" -o "$DEB" || die_net "could not download $REPO/$FILENAME"
echo "$DEB_SHA  $DEB" | sha256sum -c --quiet - || die "$DEB hash mismatch, aborting"
info "VERIFICATION SUCCESSFUL: $DEB is authentic (signed by key $FPR)"

# 6. Convert: generate build tree, patch spec, build
FAKE=""
if [ "$EUID" -ne 0 ] && command -v fakeroot >/dev/null; then FAKE="fakeroot"; fi

info "Generating RPM build tree with alien"
$FAKE alien -r -g --scripts "$DEB"

TREE="$(find . -maxdepth 1 -type d -name 'claude-desktop-*' | head -n1)"
[ -n "$TREE" ] || die "alien build tree not found"
SPEC="$(ls "$TREE"/*.spec | head -n1)"

info "Removing /usr/bin and /usr/lib directory entries from spec"
PATTERN='^(%dir[[:space:]]+)?"?/usr/(bin|lib)/?"?[[:space:]]*$'
sed -i -E "\#$PATTERN#d" "$SPEC"
if grep -qE "$PATTERN" "$SPEC"; then
  die "spec still contains /usr/bin or /usr/lib entries"
fi

# Move the spec out of the buildroot so rpmbuild doesn't see it as an unpackaged file
mv "$SPEC" "$WORK/claude-desktop.spec"
SPEC="$WORK/claude-desktop.spec"

info "Building RPM"
( cd "$TREE" && $FAKE rpmbuild --buildroot="$PWD" -bb --target x86_64 "$SPEC" )

# 7. alien's spec writes the RPM to ../ (inside $WORK), so copy it out before cleanup
mapfile -t RPMS < <(find "$WORK" -maxdepth 2 -name '*.rpm')
[ "${#RPMS[@]}" -gt 0 ] || die "rpmbuild finished but no .rpm was found"
mkdir -p "$OUTDIR"
cp -v "${RPMS[@]}" "$OUTDIR/"

info "Done: claude-desktop $VERSION"
ls -l "$OUTDIR"/*.rpm
