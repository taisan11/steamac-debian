#!/usr/bin/env bash
# Distributable FX Steam Launcher: a copy of work/out/FX Steam Launcher.app (build.sh / bundle.sh)
# re-signed with a Developer ID (hardened runtime, secure timestamp), notarized and stapled, inside
# a signed, notarized and stapled DMG with an /Applications link:
#   work/out/dist/FX Steam Launcher.app
#   work/out/dist/FX-Steam-Launcher-<CFBundleShortVersionString>.dmg
# The copy drops the dev-only SteamacBuildOut Info.plist key (this build tree's path) and gets the
# in-app update configuration (SparkleUpdates): SUFeedURL, SUPublicEDKey, SUVerifyUpdateBeforeExtraction
# and SURequireSignedFeed. Nested code is signed inside-out before the bundle: every loose Mach-O
# (Frameworks dylibs, helper tools in Resources, Sparkle's Autoupdate), then nested bundles deepest
# first (Sparkle's Updater.app, Sparkle.framework), so code added to bundle.sh later is covered
# without changes here. host/launcher/appcast.sh publishes the DMG to the update feed.
#
#   host/launcher/dist.sh [--no-notarize] [--adhoc]
#
#   --adhoc  ad-hoc sign only (no Developer ID or notarization; also skips the GPL source archive)
#            -> work/out/dist/FX-Steam-Launcher-<version>-adhoc.dmg (local/CI test builds)
#
# Env:
#   STEAMAC_SIGN_IDENTITY  codesign identity, SHA-1 or name (default: the keychain's only valid
#                          "Developer ID Application"; signed by SHA-1, so an expired or revoked
#                          certificate of the same name does not make codesign's lookup ambiguous)
#   NOTARY_PROFILE         notarytool keychain profile (default steamac-notary), created once with
#                          xcrun notarytool store-credentials steamac-notary \
#                              --apple-id <Apple ID> --team-id <team> --password <app-specific password>
#   --no-notarize          sign only (local tests; Gatekeeper rejects downloaded copies)
#   work/out/dSYMs         debug symbols from build.sh are kept as
#                          work/out/dist/FX-Steam-Launcher-<version>-dSYMs for local debugging
#   SPARKLE_FEED_URL       the appcast (default https://fxgl.github.io/steamac/appcast.xml)
#   SPARKLE_PUBLIC_KEY     its EdDSA public key (default: fxgl's release key below). A notarized build
#                          requires its private half in the keychain (generate_keys -p prints the
#                          keychain's public key), so appcast.sh can sign the release's updates. Sparkle's
#                          generate_keys in host/launcher/.build/artifacts/sparkle/Sparkle/bin; restore the
#                          private key from its offline backup with generate_keys -f FILE.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
OUT="$ROOT/work/out"
NAME="FX Steam Launcher"
SRC="$OUT/$NAME.app"
DIST="$OUT/dist"
ENTITLEMENTS="$HERE/steamac-vm.entitlements"

die() { echo "dist.sh: $*" >&2; exit 1; }

notarize=1
adhoc=0
for arg in "$@"; do
    case $arg in
        --no-notarize) notarize=0 ;;
        --adhoc) notarize=0; adhoc=1 ;;
        *) die "usage: $0 [--no-notarize] [--adhoc]" ;;
    esac
done
[[ -d $SRC ]] || die "missing $SRC (run host/launcher/build.sh)"
# An already assembled app is not an escape hatch around required components
# and guest provenance. Check it before touching dist/.
[[ -s "$SRC/Contents/Resources/virgl_render_server" && -x "$SRC/Contents/Resources/virgl_render_server" \
   && $(lipo -archs "$SRC/Contents/Resources/virgl_render_server") == x86_64 ]] \
    || die "missing or invalid Neptune render worker in $SRC (rebuild the app)"
[[ -s "$SRC/Contents/Frameworks/libd3dmetal-native.dylib" \
   && $(lipo -archs "$SRC/Contents/Frameworks/libd3dmetal-native.dylib") == x86_64 ]] \
    || die "missing or invalid D3DMetal adapter in $SRC (rebuild the app)"
for notice in virglrenderer-Neptune/COPYING virglrenderer-Neptune/LICENSE-neptune-protocol \
              virglrenderer-Neptune-directx-native/LICENSE d3dmetal-native/LICENSE \
              d3dmetal-native-directx-native/LICENSE Neptune-guest/docs/license.rst \
              Neptune-guest/licenses/MIT Neptune-guest/licenses/Apache-2.0 Neptune-guest/LICENSE-neptune-protocol \
              Neptune-guest-MinGW-w64/COPYING.MinGW-w64-runtime.txt Neptune-guest-MinGW-w64/COPYING.MinGW-w64.txt \
              Neptune-guest-MinGW-w64/COPYING Neptune-guest-LLVM/LICENSE.TXT THIRD-PARTY-NOTICES.txt; do
    [[ -s "$SRC/Contents/Resources/licenses/$notice" ]] || die "missing Neptune license $notice in $SRC (rebuild the app)"
done
# Releases ship every UI string in every language (build.sh only warns).
if [[ $adhoc == 0 ]]; then
    python3 "$HERE/l10n.py" check --strict
else
    python3 "$HERE/l10n.py" check || true
fi

if [[ $adhoc == 1 ]]; then
    sign_id=-
    identity="ad-hoc"
    team=
else
    # Valid identities only, as "<SHA-1> <name>".
    valid=$(security find-identity -v -p codesigning \
        | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) "\(Developer ID Application: .*\)"$/\1 \2/p' | sort -u)
    want=${STEAMAC_SIGN_IDENTITY:-}
    if [[ -n $want ]]; then
        match=$(awk -v w="$want" '$1 == w || substr($0, 42) == w' <<<"$valid")
    else
        match=$valid
    fi
    [[ -n $match ]] || die "no valid \"Developer ID Application\" identity${want:+ matching '$want'} in the keychain"
    [[ $(wc -l <<<"$match") -eq 1 ]] \
        || die "several Developer ID identities, pick one (SHA-1 or name) with STEAMAC_SIGN_IDENTITY:"$'\n'"$match"
    sign_id=${match%% *}
    identity=${match#* }
    team=$(sed -n 's/.*(\([A-Z0-9]\{10\}\))$/\1/p' <<<"$identity")
    [[ -n $team ]] || die "cannot read the team ID from identity '$identity'"
fi

profile=${NOTARY_PROFILE:-steamac-notary}
if [[ $notarize == 1 ]]; then
    # Fail before signing if the credentials are missing.
    xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 \
        || die "notarytool profile '$profile' is not usable; create it with:
  xcrun notarytool store-credentials $profile --apple-id <Apple ID> --team-id $team --password <app-specific password>
(or set NOTARY_PROFILE, or pass --no-notarize for a local test build)"
fi

# In-app updates (SparkleUpdates): releases always carry the feed and its public key.
SPARKLE_BIN="$HERE/.build/artifacts/sparkle/Sparkle/bin"
feed=${SPARKLE_FEED_URL:-https://fxgl.github.io/steamac/appcast.xml}
# fxgl's release key (public half; the private half exists only in the maintainer's keychain and its
# offline backup). Installed copies accept only updates it signed: never change it for fxgl releases.
ed_key=${SPARKLE_PUBLIC_KEY:-ML1BKHcTTwKlVSLtTdMvyk7Fhwg35VN1nUp+o4fezt8=}
if [[ $notarize == 1 ]]; then
    keychain_key=$("$SPARKLE_BIN/generate_keys" -p 2>/dev/null || true)
    [[ $keychain_key == "$ed_key" ]] || die "the keychain's Sparkle key (${keychain_key:-none}) is not $ed_key: appcast.sh could
not sign this release's updates; import the key backup with $SPARKLE_BIN/generate_keys -f <file>
(or set SPARKLE_PUBLIC_KEY for another feed)"
fi

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$SRC/Contents/Info.plist")
DMG_NAME="FX-Steam-Launcher-$version.dmg"
[[ $adhoc == 0 ]] || DMG_NAME="FX-Steam-Launcher-$version-adhoc.dmg"
mkdir -p "$DIST"
GPL_SOURCES=
if [[ $adhoc == 0 ]]; then
    GPL_SOURCES="$DIST/FX-Steam-Launcher-$version-gpl-sources.tar"
    "$ROOT/scripts/gpl-sources.sh"
    [[ -f $GPL_SOURCES ]] || die "source archive does not match app version $version"
else
    echo "ad-hoc build: skipping the GPL source archive"
fi
WORK="$DIST/.work.$$"
rm -rf "$WORK"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK"
APP="$WORK/$NAME.app"
ditto "$SRC" "$APP"
toolkit=$(find "$APP/Contents" \( -iname 'D3DMetal.framework' -o -iname 'libd3dshared.dylib' \) -print -quit)
[[ -z "$toolkit" ]] || die "the app must not contain Apple Game Porting Toolkit binaries: $toolkit"
/usr/libexec/PlistBuddy -c 'Delete :SteamacBuildOut' "$APP/Contents/Info.plist" 2>/dev/null || true
# Official builds count as release only when this key names the team whose Developer ID signed
# the running code (BuildInfo.buildKind); everything else counts as "source-build".
if [[ $notarize == 1 ]]; then
    /usr/libexec/PlistBuddy -c "Add :SteamacDistTeamID string $team" "$APP/Contents/Info.plist"
fi
for entry in "SUFeedURL string $feed" "SUPublicEDKey string $ed_key" \
             "SUVerifyUpdateBeforeExtraction bool true" "SURequireSignedFeed bool true"; do
    /usr/libexec/PlistBuddy -c "Add :$entry" "$APP/Contents/Info.plist"
done
echo "in-app updates from $feed (EdDSA public key $ed_key)"

echo "=== signing with \"$identity\""
if [[ $adhoc == 1 ]]; then
    sign() { codesign --force --sign - "$@"; }
else
    sign() { codesign --force --timestamp --options runtime --sign "$sign_id" "$@"; }
fi
main_exe="$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")"
bundles=()      # nested bundles, deepest first
bundle_exes=()  # their main executables (signed with the bundle)
while IFS= read -r -d '' b; do
    bundles+=("$b")
    case $b in
        *.framework) bundle_exes+=("$b/Versions/$(readlink "$b/Versions/Current")/$(basename "$b" .framework)") ;;
        *) bundle_exes+=("$b/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$b/Contents/Info.plist")") ;;
    esac
done < <(find "$APP/Contents" -depth -type d \( -name '*.app' -o -name '*.framework' -o -name '*.xpc' \) -print0)
nested=()
while IFS= read -r -d '' f; do
    [[ $f == "$main_exe" ]] && continue
    for e in ${bundle_exes[@]+"${bundle_exes[@]}"}; do [[ $f == "$e" ]] && continue 2; done
    file -b "$f" | grep -q '^Mach-O' && nested+=("$f")
done < <(find "$APP/Contents" -type f -print0)
# The Intel worker can open the same-team adapter and Apple's signed D3DMetal
# with standard hardened-runtime library validation. Do not copy the main
# application's entitlements to this executable.
for f in "${nested[@]}"; do sign "$f"; done
for b in ${bundles[@]+"${bundles[@]}"}; do sign "$b"; done
sign --entitlements "$ENTITLEMENTS" "$APP"

codesign --verify --deep --strict "$APP"
if [[ $adhoc == 0 ]]; then
    for f in "$main_exe" "${nested[@]}" ${bundles[@]+"${bundles[@]}"}; do
        info=$(codesign -dv "$f" 2>&1)
        grep -q "TeamIdentifier=$team" <<<"$info" || die "${f#"$APP/"}: not signed by team $team"
        grep -q 'flags=0x10000(runtime)' <<<"$info" || die "${f#"$APP/"}: hardened runtime flag missing"
        grep -q '^Timestamp=' <<<"$info" || die "${f#"$APP/"}: no secure timestamp"
        echo "  ok ${f#"$APP/"}"
    done
fi
codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -p - | sed 's/^/  /'

# notarize <file>: submit, wait, print the log and fail unless Accepted.
notarize() {
    local json id status
    json=$(xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format json) || true
    id=$(plutil -extract id raw -o - - <<<"$json" 2>/dev/null || true)
    status=$(plutil -extract status raw -o - - <<<"$json" 2>/dev/null || true)
    echo "  notarytool: ${id:-?} ${status:-no status}"
    if [[ $status != Accepted ]]; then
        echo "$json" >&2
        [[ -n $id ]] && xcrun notarytool log "$id" --keychain-profile "$profile" >&2
        die "notarization of ${1##*/} failed"
    fi
}

if [[ $notarize == 1 ]]; then
    echo "=== notarizing the app"
    ditto -c -k --keepParent "$APP" "$WORK/app.zip"
    notarize "$WORK/app.zip"
    xcrun stapler staple -q "$APP"
    xcrun stapler validate -q "$APP"
    spctl -a -t exec -vv "$APP"
fi

echo "=== building $DMG_NAME"
mkdir -p "$WORK/dmg"
ditto "$APP" "$WORK/dmg/$NAME.app"
ln -s /Applications "$WORK/dmg/Applications"
# Size the temporary volume from the logical file sizes (guest components are downloaded at
# runtime, so the app bundle itself is small; this also tolerates any sparse file in the bundle).
logical_mib=$(find "$WORK/dmg" -type f -exec stat -f %z {} + | awk '{ s += $1 } END { printf "%d", (s + 1048575) / 1048576 }')
size_mib=$(( logical_mib * 115 / 100 + 128 ))
hdiutil create -quiet -volname "$NAME" -size "${size_mib}m" -srcfolder "$WORK/dmg" -fs HFS+ -format ULFO -ov "$WORK/$DMG_NAME"
if [[ $adhoc == 1 ]]; then
    codesign --force --sign - "$WORK/$DMG_NAME"
else
    codesign --force --timestamp --sign "$sign_id" "$WORK/$DMG_NAME"
fi

if [[ $notarize == 1 ]]; then
    echo "=== notarizing the DMG"
    notarize "$WORK/$DMG_NAME"
    xcrun stapler staple -q "$WORK/$DMG_NAME"
    xcrun stapler validate -q "$WORK/$DMG_NAME"
    spctl -a -t open --context context:primary-signature -vv "$WORK/$DMG_NAME"
fi

rm -rf "$DIST/$NAME.app" "$DIST/$DMG_NAME"
mv "$APP" "$DIST/$NAME.app"
mv "$WORK/$DMG_NAME" "$DIST/$DMG_NAME"
echo "built $DIST/$DMG_NAME ($(du -h "$DIST/$DMG_NAME" | cut -f1), sha256 $(shasum -a 256 "$DIST/$DMG_NAME" | cut -d' ' -f1))"
if [[ -n $GPL_SOURCES ]]; then
    echo "GPL sources: $GPL_SOURCES ($(du -h "$GPL_SOURCES" | cut -f1), sha256 $(shasum -a 256 "$GPL_SOURCES" | cut -d' ' -f1))"
fi
if [[ $adhoc == 1 ]]; then
    echo "AD-HOC signed DMG (not for distribution): no Developer ID, no notarization, no GPL source archive"
else
    [[ $notarize == 1 ]] || echo "NOT notarized (--no-notarize): Gatekeeper blocks this DMG once downloaded"
fi
echo "update feed: after attaching $DMG_NAME to the GitHub release v$version, run host/launcher/appcast.sh"

# Debug symbols are kept beside the DMG for local debugging.
if [[ -d "$OUT/dSYMs" ]]; then
    kept="$DIST/FX-Steam-Launcher-$version-dSYMs"
    rm -rf "$kept"
    cp -R "$OUT/dSYMs" "$kept"
    echo "debug symbols: $kept"
fi
