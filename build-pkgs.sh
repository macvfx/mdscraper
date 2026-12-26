#!/bin/bash
# build-pkgs.sh - build installer packages of mdscraper, for Munki or another Mac management tool
# (or a double-click on one machine).
#
#   ./build-pkgs.sh                          script and tools packages, unsigned, into ./build
#   ./build-pkgs.sh --map ~/mdscraper.map    the same, plus a package of that map (first deployment)
#   ./build-pkgs.sh --only map --map FILE    just the map's package
#   ./build-pkgs.sh --only script            just the script's package
#   ./build-pkgs.sh --combined --map FILE    one package holding both the script and that map
#   ./build-pkgs.sh --id-prefix com.example.mdscraper     your own package identifiers
#
# Packages:
#   mdscraper-<version>.pkg        the script P5 runs, installed as /Library/Scripts/mdscraper.sh.
#                                  Its version is the script's own VERSION, so Munki sees each new
#                                  script as an update. It holds no map, so updating it never
#                                  touches the map a machine already has.
#   mdscraper-tools-<version>.pkg  mdscraper-map.sh, mdscraper-batch.sh, test-mdscraper.sh and the
#                                  example maps, in /Library/Scripts/mdscraper-tools/, with their
#                                  own copy of mdscraper.sh beside them (the map and batch tools
#                                  need it). P5 keeps using /Library/Scripts/mdscraper.sh. Its
#                                  version is the script's version plus the number of commits that
#                                  changed these files (0.6.1.4), so a change to a tool alone is still
#                                  an update. Override with --tools-version.
#   mdscraper-map-<version>.pkg    only with --map FILE: that map, installed as
#                                  /Library/Scripts/mdscraper.map beside the script. Its version is
#                                  the time it was built (2026.1213.1405) unless --map-version is
#                                  given, so a rebuilt map is always newer. Installing it replaces
#                                  the map that is there. The map is checked with
#                                  mdscraper.sh --check-map first; whether the index has its fields
#                                  is checked on the P5 server with mdscraper-map.sh INDEX --check.
#   mdscraper-combined-<version>.pkg  only with --combined --map FILE, and then the only one built:
#                                  the script and the map together, so there is no install order to
#                                  get wrong. For Macs that all use the same map: every update of it
#                                  REPLACES THE MAP on the Mac. Its version is the script's version
#                                  followed by the map's (0.6.2.2026.1225.2253), so a change to either
#                                  is an update. Give a Mac this package or the separate script and map
#                                  packages, not both.
#
# Each file is copied without extended attributes or resource forks (no quarantine or provenance
# flag), made mode 755 (scripts) or 644 (maps: mdscraper refuses a map others can write), and
# packaged owned by root:wheel. The built package is opened again and its file list, modes and
# owners checked against what was staged. A .sha256.txt is written beside each.
#
# Signing: these packages are unsigned, which Munki installs without complaint. For a signed and
# notarized package, --sign hands each staged payload to build-sign-notarize-pkg.sh from
# mac-release-kit ($MAC_RELEASE_KIT, or a mac-release-kit folder beside this repo), which needs a
# "Developer ID Installer" identity in $MAC_PKG_SIGN_IDENTITY and a notarytool profile.
#
# Options:
#   --map FILE               also build the map's package from FILE
#   --combined               one package of the script and the map (needs --map; not with --only)
#   --map-version X          version of the map package (numbers and dots)
#   --only script|tools|map  build one package (map needs --map)
#   --output-dir DIR         default ./build beside this file
#   --id-prefix PREFIX       identifiers PREFIX, PREFIX.tools, PREFIX.map and PREFIX.combined (default
#                            com.github.macvfx.mdscraper). Keep it the same from one version to the
#                            next: it is the receipt name (pkgutil --pkg-info PREFIX) a machine is
#                            checked against.
#   --tools-version X        version of the tools package
#   --sign                   sign and notarize with mac-release-kit (see above)
#   --skip-notarize          with --sign: sign only, for a local check
#   -h, --help
#
# Exit status: 0 built, 1 a check failed, 2 bad usage or a missing tool.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/mdscraper.sh"
TOOLS="mdscraper-batch.sh mdscraper-map.sh test-mdscraper.sh"
MAPS="copytrust.map example.map exiftool-sh.map"

ONLY=""; OUT_DIR="$HERE/build"; ID_PREFIX="com.github.macvfx.mdscraper"; TOOLS_VERSION=""
MAP_FILE=""; MAP_VERSION=""; COMBINED=""; SIGN=""; SKIP_NOTARIZE=""

die()   { printf 'build-pkgs: %s\n' "$1" >&2; exit "${2:-1}"; }
usage() { sed -n '2,/^# Exit status/s/^# \{0,1\}//p' "$0"; }
need()  { [ $# -ge 2 ] && [ -n "$2" ] || die "$1 needs a value" 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --only)          need "$@"; ONLY="$2"; shift 2 ;;
        --output-dir)    need "$@"; OUT_DIR="$2"; shift 2 ;;
        --id-prefix)     need "$@"; ID_PREFIX="$2"; shift 2 ;;
        --tools-version) need "$@"; TOOLS_VERSION="$2"; shift 2 ;;
        --map)           need "$@"; MAP_FILE="$2"; shift 2 ;;
        --combined)      COMBINED=1; shift ;;
        --map-version)   need "$@"; MAP_VERSION="$2"; shift 2 ;;
        --sign)          SIGN=1; shift ;;
        --skip-notarize) SKIP_NOTARIZE=1; shift ;;
        -h|--help)       usage; exit 0 ;;
        *)               usage >&2; die "unknown option: $1" 2 ;;
    esac
done

case "$ONLY" in ""|script|tools|map) ;; *) die "--only takes script, tools or map, not '$ONLY'" 2 ;; esac
if [ -n "$COMBINED" ]; then
    [ -n "$MAP_FILE" ] || die "--combined needs --map FILE" 2
    [ -z "$ONLY" ] || die "--combined builds one package of its own; leave out --only" 2
    ONLY=combined
fi
[ "$ONLY" != map ] || [ -n "$MAP_FILE" ] || die "--only map needs --map FILE" 2
[ -z "$MAP_VERSION" ] || [ -n "$MAP_FILE" ] || die "--map-version only applies with --map" 2
[ -z "$MAP_FILE" ] || [ -z "$ONLY" ] || [ "$ONLY" = map ] || [ -n "$COMBINED" ] || die "--map with --only $ONLY would not build the map; leave out --only, or use --only map" 2
case "$ID_PREFIX" in *[!A-Za-z0-9.-]*|.*|*.) die "--id-prefix must be a reverse-DNS name like com.example.mdscraper" 2 ;; esac
for v in "$TOOLS_VERSION" "$MAP_VERSION"; do
    case "$v" in *[!0-9.]*|.*|*.) die "a version must be numbers and dots, like 1.2.3, not '$v'" 2 ;; esac
done
[ -z "$SKIP_NOTARIZE" ] || [ -n "$SIGN" ] || die "--skip-notarize only applies with --sign" 2
for tool in pkgbuild pkgutil lsbom ditto xattr shasum; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool not found (this needs macOS)" 2
done

KIT_PKG=""
if [ -n "$SIGN" ]; then
    for kit in "${MAC_RELEASE_KIT:-}" "$HERE/../mac-release-kit"; do
        [ -n "$kit" ] && [ -x "$kit/scripts/build-sign-notarize-pkg.sh" ] && { KIT_PKG="$kit/scripts/build-sign-notarize-pkg.sh"; break; }
    done
    [ -n "$KIT_PKG" ] || die "--sign needs mac-release-kit: set MAC_RELEASE_KIT to its folder" 2
fi

# ------------------------------------------------------------------ versions and checks
[ -f "$SCRIPT" ] || die "mdscraper.sh not found beside this file ($HERE)"
VERSION=$(sed -n 's/^VERSION="\(.*\)"$/\1/p' "$SCRIPT" | head -1)
case "$VERSION" in ""|*[!0-9.]*) die "could not read a version from VERSION= in mdscraper.sh" ;; esac

for f in mdscraper.sh $TOOLS; do
    [ -f "$HERE/$f" ] || die "missing $f"
    bash -n "$HERE/$f" 2>/dev/null || die "$f has a syntax error (bash -n)"
done
for f in $MAPS; do [ -f "$HERE/$f" ] || die "missing $f"; done
if [ -n "$MAP_FILE" ]; then
    [ -f "$MAP_FILE" ] && [ -r "$MAP_FILE" ] || die "cannot read the map $MAP_FILE" 2
    case "$MAP_FILE" in /*) ;; *) MAP_FILE="$PWD/$MAP_FILE";; esac
    [ -n "$MAP_VERSION" ] || MAP_VERSION=$(date '+%Y.%m%d.%H%M')
fi

in_git() { git -C "$HERE" rev-parse --is-inside-work-tree >/dev/null 2>&1; }
warn_dirty() {   # a package version only tells the truth about committed files
    in_git || return 0
    local dirty; dirty=$(cd "$HERE" && git status --porcelain -- "$@" 2>/dev/null)
    [ -z "$dirty" ] || printf 'build-pkgs: WARNING uncommitted changes, so this version does not identify them:\n%s\n' "$dirty" >&2
}

if [ -z "$TOOLS_VERSION" ] && [ "$ONLY" != script ] && [ "$ONLY" != map ] && [ -z "$COMBINED" ]; then
    in_git || die "not a git checkout, so the tools version cannot be worked out; pass --tools-version" 2
    # shellcheck disable=SC2086
    n=$(cd "$HERE" && git rev-list --count HEAD -- mdscraper.sh $TOOLS $MAPS 2>/dev/null)
    [ -n "$n" ] || die "could not count commits; pass --tools-version"
    TOOLS_VERSION="$VERSION.$n"
fi

mkdir -p "$OUT_DIR" || die "cannot create $OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mdscraper-pkg.XXXXXX")" || die "mktemp failed"
trap 'rm -rf "$WORK"' EXIT

# ------------------------------------------------------------------ build one package
# build NAME IDENTIFIER VERSION INSTALL_LOCATION ENTRY...   where ENTRY is MODE:SOURCE:NAME
# (SOURCE relative to this folder, or absolute; NAME is what it is installed as).
build() {
    local name="$1" id="$2" ver="$3" dest="$4"; shift 4
    local stage="$WORK/$name" pkg="$OUT_DIR/$name-$ver.pkg" e mode src file
    mkdir -p "$stage"; chmod 755 "$stage"
    for e in "$@"; do
        mode=${e%%:*}; src=${e#*:}; file=${src##*:}; src=${src%:*}
        case "$src" in /*) ;; *) src="$HERE/$src";; esac
        ditto --noextattr --norsrc "$src" "$stage/$file" || die "copy failed: $src"
        chmod "$mode" "$stage/$file"
    done
    xattr -cr "$stage" 2>/dev/null
    find "$stage" \( -name '.DS_Store' -o -name '._*' \) -delete

    if [ -n "$SIGN" ]; then
        local extra=(); [ -n "$SKIP_NOTARIZE" ] && extra=(--skip-notarize)
        "$KIT_PKG" --payload "$stage" --install-location "$dest" --identifier "$id" \
            --version "$ver" --pkg-name "$name-$ver" --output-dir "$OUT_DIR" "${extra[@]}" \
            || die "mac-release-kit could not build $name-$ver.pkg"
    else
        rm -f "$pkg"
        pkgbuild --root "$stage" --install-location "$dest" --identifier "$id" --version "$ver" \
            --ownership recommended "$pkg" >/dev/null || die "pkgbuild failed for $name"
        (cd "$OUT_DIR" && shasum -a 256 "$(basename "$pkg")" > "$name-$ver.sha256.txt")
    fi
    [ -f "$pkg" ] || die "no package was written at $pkg"

    # Open what was built. Expect every staged file with its mode, root:wheel; nothing more.
    # "._name" entries are how a package stream carries attributes, not files, and are skipped.
    local x="$WORK/x-$name"; rm -rf "$x"
    pkgutil --expand "$pkg" "$x" >/dev/null || die "cannot open $pkg"
    local bom; bom=$(lsbom "$x/Bom" | grep -v '/\._')
    local want got
    want=$(for e in "$@"; do mode=${e%%:*}; printf './%s\t100%s\t0/0\n' "${e##*:}" "$mode"; done | sort)
    got=$(printf '%s\n' "$bom" | awk -F'\t' '$2 ~ /^100/ {print $1 "\t" $2 "\t" $3}' | sort)
    [ "$want" = "$got" ] || die "$name: the package holds different files, modes or owners than were staged:
want:
$want
got:
$got"
    # "." is the install folder itself; installing gives it this mode, so it must stay 755.
    printf '%s\n' "$bom" | awk -F'\t' '$1 == "." {found=1; if ($2 != "40755" || $3 != "0/0") exit 1} END {exit !found}' \
        || die "$name: the install folder $dest would not be mode 755 owned by root:wheel"
    grep -q "identifier=\"$id\"" "$x/PackageInfo" && grep -q "version=\"$ver\"" "$x/PackageInfo" \
        || die "$name: identifier or version in the package is not $id $ver"

    printf 'Built %s\n  identifier %s, version %s, installs %s file(s) in %s\n' \
        "$pkg" "$id" "$ver" "$#" "$dest"
}

# ------------------------------------------------------------------ the map, checked before anything is built
if [ -n "$MAP_FILE" ]; then
    # Checked as it will be installed: beside a copy of the script, mode 644.
    mkdir "$WORK/mapcheck"; cp "$SCRIPT" "$WORK/mapcheck/mdscraper.sh"
    ditto --noextattr --norsrc "$MAP_FILE" "$WORK/mapcheck/mdscraper.map"; chmod 644 "$WORK/mapcheck/mdscraper.map"
    out=$(/bin/bash "$WORK/mapcheck/mdscraper.sh" --check-map 2>&1) \
        || die "the map does not pass mdscraper.sh --check-map:
$(printf '%s\n' "$out" | sed "s|$WORK/mapcheck/||")"
fi

# ------------------------------------------------------------------ the packages
if [ -z "$ONLY" ] || [ "$ONLY" = script ]; then
    warn_dirty mdscraper.sh
    build mdscraper "$ID_PREFIX" "$VERSION" /Library/Scripts 755:mdscraper.sh:mdscraper.sh
fi
if [ -z "$ONLY" ] || [ "$ONLY" = tools ]; then
    entries=(755:mdscraper.sh:mdscraper.sh)
    for f in $TOOLS; do entries+=("755:$f:$f"); done
    for f in $MAPS; do entries+=("644:$f:$f"); done
    # shellcheck disable=SC2086
    warn_dirty mdscraper.sh $TOOLS $MAPS
    build mdscraper-tools "$ID_PREFIX.tools" "$TOOLS_VERSION" /Library/Scripts/mdscraper-tools "${entries[@]}"
fi
if [ -n "$COMBINED" ]; then
    warn_dirty mdscraper.sh
    build mdscraper-combined "$ID_PREFIX.combined" "$VERSION.$MAP_VERSION" /Library/Scripts \
        755:mdscraper.sh:mdscraper.sh "644:$MAP_FILE:mdscraper.map"
elif [ -n "$MAP_FILE" ]; then
    build mdscraper-map "$ID_PREFIX.map" "$MAP_VERSION" /Library/Scripts "644:$MAP_FILE:mdscraper.map"
fi

cat <<EOF

Next: import into Munki (munkiimport <package>) or install on one machine
(sudo installer -pkg <package> -target /). Then, on each machine:
  /Library/Scripts/mdscraper.sh --check-map
and on the P5 server, that the index has the map's fields:
  bash /Library/Scripts/mdscraper-tools/mdscraper-map.sh INDEX --check /Library/Scripts/mdscraper.map
A package does not change any P5 plan: set the plan's metadata script yourself.
EOF
exit 0
