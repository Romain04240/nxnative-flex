#!/bin/zsh
set -euo pipefail

if (( $# != 3 )); then
    print -u2 'Usage: Scripts/sign-distribution-app.sh STAGED_APP DEVELOPER_ID_PROFILE SIGNING_CERTIFICATE_SHA1'
    exit 2
fi

app=$1
profile=$2
identity=$3
scripts=${0:A:h}
info="$app/Contents/Info.plist"
[[ -f "$info" && -f "$profile" && "$identity" =~ '^[[:xdigit:]]{40}$' ]]

work=$(mktemp -d -t nxnative-flex-signing)
trap '/bin/rm -R -- "$work"' EXIT
/usr/bin/install -m 600 "$profile" "$work/embedded.provisionprofile"
/usr/bin/security cms -D -i "$work/embedded.provisionprofile" > "$work/profile.plist"
/bin/zsh "$scripts/validate-distribution-profile.sh" "$info" "$work/profile.plist" "$identity"

/usr/bin/install -m 644 "$work/embedded.provisionprofile" "$app/Contents/embedded.provisionprofile"
/usr/bin/codesign --force --sign "$identity" --options runtime --timestamp \
    --entitlements "$scripts/../Resources/DistributionEntitlements.plist" "$app"
/usr/bin/codesign --verify --strict "$app"
