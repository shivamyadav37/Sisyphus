#!/bin/bash
# Builds a versioned, drag-to-install disk image for Sisyphus using only the
# tools that ship with macOS (hdiutil + PlistBuddy + Finder scripting).
#
#   ./package.sh                # package the version currently in Info.plist
#   ./package.sh --version 0.2.0   # bump Info.plist, build, package, tag
#   ./package.sh --no-build     # reuse dist/Sisyphus.app as-is
#   ./package.sh --no-layout    # skip the Finder window arrangement
#
# Output: dist/Sisyphus-<version>.dmg (+ .sha256)
set -euo pipefail
cd "$(dirname "$0")"

root="$PWD"
plist="$root/Info.plist"
app="$root/dist/Sisyphus.app"
work="$root/.build/dmg"
background="$root/assets/dmg-background.png"
volname="Sisyphus"

version=""
do_build=1
do_layout=1
do_tag=0

usage() {
    sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)  version="${2:-}"; shift 2 ;;
        --no-build) do_build=0; shift ;;
        --no-layout) do_layout=0; shift ;;
        --tag)      do_tag=1; shift ;;
        -h|--help)  usage ;;
        *) echo "package.sh: unknown option $1" >&2; exit 1 ;;
    esac
done

plist_get() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }
plist_set() { /usr/libexec/PlistBuddy -c "Set :$1 $2" "$plist"; }

if [[ -n "$version" ]]; then
    if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
        echo "package.sh: version must look like 1.2 or 1.2.3 (got '$version')" >&2
        exit 1
    fi
    plist_set CFBundleShortVersionString "$version"
    plist_set CFBundleVersion "$version"
    echo "→ Info.plist version set to $version"
fi

version="$(plist_get CFBundleShortVersionString)"
build="$(plist_get CFBundleVersion)"
dmg="$root/dist/Sisyphus-${version}.dmg"

echo "→ Sisyphus $version (build $build)"

if [[ $do_build -eq 1 ]]; then
    ./build.sh
fi
[[ -d "$app" ]] || { echo "package.sh: $app not found, run ./build.sh first" >&2; exit 1; }

# --- stage the volume -------------------------------------------------------
rm -rf "$work"
mkdir -p "$work/root/.background"
cp -R "$app" "$work/root/Sisyphus.app"
ln -s /Applications "$work/root/Applications"
if [[ -f "$background" ]]; then
    cp "$background" "$work/root/.background/background.png"
else
    do_layout=0
fi
# Strip the quarantine-ish leftovers that would otherwise ship inside the image.
xattr -cr "$work/root/Sisyphus.app" 2>/dev/null || true

# --- build a read/write image, arrange it with Finder, then compress --------
rw="$work/Sisyphus-rw.dmg"
mb=$(( $(du -sm "$work/root" | cut -f1) + 32 ))
hdiutil create -quiet -fs HFS+ -srcfolder "$work/root" -volname "$volname" -format UDRW -size "${mb}m" "$rw"

mounted=0
detach() {
    if [[ $mounted -eq 1 ]]; then hdiutil detach "$mountpoint" -quiet -force >/dev/null 2>&1 || true; fi
}
trap detach EXIT

attach_out=$(hdiutil attach -readwrite -noverify -noautoopen "$rw")
# hdiutil prints one line per device; only the volume line has a mount point.
mountpoint=$(printf '%s\n' "$attach_out" | awk -F'\t' 'NF >= 3 && $3 ~ /^\// {print $3; exit}')
mounted=1
[[ -d "$mountpoint" ]] || { echo "package.sh: could not mount $rw" >&2; exit 1; }

if [[ $do_layout -eq 1 ]]; then
    # This needs permission to control Finder. If it is refused the image still
    # builds, it just keeps the default window arrangement.
    if ! osascript <<APPLESCRIPT 2>/dev/null
tell application "Finder"
    tell disk "$volname"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {400, 200, 1060, 620}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 128
        set background picture of opts to file ".background:background.png"
        set position of item "Sisyphus.app" of container window to {170, 215}
        set position of item "Applications" of container window to {490, 215}
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT
    then
        echo "⚠︎  Finder layout skipped (grant Automation access to your terminal, or run again)"
    fi
fi

sync
hdiutil detach "$mountpoint" -quiet
mounted=0

rm -f "$dmg"
hdiutil convert -quiet "$rw" -format UDZO -imagekey zlib-level=9 -o "$dmg"
rm -rf "$work"

# --- report -----------------------------------------------------------------
sum="$(shasum -a 256 "$dmg" | awk '{print $1}')"
printf '%s  %s\n' "$sum" "$(basename "$dmg")" > "$dmg.sha256"

size="$(du -h "$dmg" | cut -f1)"
echo "✓ $dmg ($size)"
echo "  sha256 $sum"

if [[ $do_tag -eq 1 ]]; then
    if git -C "$root" rev-parse --git-dir >/dev/null 2>&1; then
        if git -C "$root" rev-parse "v$version" >/dev/null 2>&1; then
            echo "  tag v$version already exists, left alone"
        else
            git -C "$root" tag -a "v$version" -m "Sisyphus $version"
            echo "  tagged v$version (push it with: git push origin v$version)"
        fi
    fi
fi

cat <<EOF

Next:
  open "$dmg"                       # check the window layout
  git push origin v$version         # if you tagged this build
EOF
