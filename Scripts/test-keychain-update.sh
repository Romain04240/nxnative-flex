#!/bin/zsh
set -euo pipefail

if (( $# != 2 && $# != 4 )); then
    print -u2 'Usage: Scripts/test-keychain-update.sh PROFILE CERT_SHA1 [UPDATED_PROFILE UPDATED_CERT_SHA1]'
    exit 2
fi

root=${0:A:h:h}
profile_v1=${1:A}
certificate_v1=$2
profile_v2=${3:-$profile_v1}
profile_v2=${profile_v2:A}
certificate_v2=${4:-$certificate_v1}

mkdir -p "$root/.build"
work=$(mktemp -d "$root/.build/KeychainUpdate.XXXXXX")
name='NXNative Flex Keychain Test.app'
mountpoint="$work/mount"
installed="$work/installed/$name"
fallback="$work/v1/$name/Contents/MacOS/KeychainUpdate"
item=$(/usr/bin/uuidgen)
needs_cleanup=no
mounted=no

cleanup() {
    local result=$?
    trap - EXIT ZERR INT TERM
    local cleanup_failed=no
    if [[ "$mounted" == yes || -d "$mountpoint/$name" ]]; then
        if ! /usr/bin/hdiutil detach "$mountpoint" -quiet; then
            print -u2 "Could not detach the test volume at $mountpoint."
            cleanup_failed=yes
        fi
    fi
    if [[ "$needs_cleanup" == yes ]] && ! "$fallback" remove "$item"; then
        print -u2 "The synthetic item still needs cleanup. Run: ${(q)fallback} remove $item"
        cleanup_failed=yes
    fi
    if [[ "$cleanup_failed" == yes ]]; then exit 1; fi
    /bin/rm -R -- "$work"
    return "$result"
}
# Under zsh, errexit inside a function can skip the EXIT trap.
trap cleanup EXIT ZERR
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p "$mountpoint" "$work/installed"

v2_source="$root/Sources/Flex/KeychainKeys.swift"
if [[ "${FLEX_SMOKE_MUTATE_SERVICE:-0}" == 1 ]]; then
    /usr/bin/sed -E 's/^([[:space:]]*init[(]service: String = KeychainKeys[.]productionService)([)] [{])$/\1 + ".changed"\2/' \
        "$v2_source" > "$work/KeychainKeys.swift"
    if /usr/bin/cmp -s "$v2_source" "$work/KeychainKeys.swift"; then
        print -u2 'Could not change the default Keychain service for the negative test.'
        exit 2
    fi
    v2_source="$work/KeychainKeys.swift"
fi

build_dmg() {
    local version=$1 profile=$2 certificate=$3
    local staging="$work/v$version"
    local app="$staging/$name"
    local -a sources
    if [[ "$version" == 1 ]]; then
        sources=("$root/Scripts/Fixtures/KeychainUpdateV1.swift")
    else
        sources=("$v2_source" "$root/Scripts/Fixtures/KeychainUpdate.swift")
    fi
    mkdir -p "$app/Contents/MacOS"
    /bin/cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
    /usr/bin/plutil -replace CFBundleExecutable -string KeychainUpdate "$app/Contents/Info.plist"
    /usr/bin/plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
    /usr/bin/plutil -replace CFBundleShortVersionString -string "0.0.$version" "$app/Contents/Info.plist"
    /usr/bin/xcrun swiftc -target arm64-apple-macos14.0 -parse-as-library \
        -module-cache-path "$root/.build/out/ModuleCache.noindex" "${sources[@]}" \
        -o "$app/Contents/MacOS/KeychainUpdate"
    "$root/Scripts/sign-distribution-app.sh" "$app" "$profile" "$certificate"
    /usr/bin/hdiutil create -quiet -srcfolder "$staging" -format UDZO \
        -volname "Flex Keychain v$version" "$work/v$version.dmg"
    /usr/bin/codesign --sign "$certificate" --timestamp "$work/v$version.dmg"
    /usr/bin/codesign --verify --strict "$work/v$version.dmg"
}

install_from_dmg() {
    local version=$1
    local image="$work/v$version.dmg"
    if [[ "$version" == 2 && "${FLEX_SMOKE_FAIL_SECOND_MOUNT:-0}" == 1 ]]; then
        image="$work/missing-v2.dmg"
        print -u2 'Forcing a mount failure for the second DMG.'
    fi
    /usr/bin/hdiutil attach "$image" -readonly -nobrowse -quiet -mountpoint "$mountpoint"
    mounted=yes
    /usr/bin/codesign --verify --strict "$mountpoint/$name"
    /usr/bin/ditto "$mountpoint/$name" "$installed"
    /usr/bin/hdiutil detach "$mountpoint" -quiet
    mounted=no
    /usr/bin/codesign --verify --strict "$installed"
    [[ "$(/usr/bin/plutil -extract CFBundleVersion raw "$installed/Contents/Info.plist")" == "$version" ]]
}

build_dmg 1 "$profile_v1" "$certificate_v1"
build_dmg 2 "$profile_v2" "$certificate_v2"
install_from_dmg 1
needs_cleanup=yes
"$installed/Contents/MacOS/KeychainUpdate" store "$item"
/bin/mv "$installed" "$work/Previous.app"
install_from_dmg 2
"$installed/Contents/MacOS/KeychainUpdate" read "$item"
"$installed/Contents/MacOS/KeychainUpdate" remove "$item"
needs_cleanup=no
