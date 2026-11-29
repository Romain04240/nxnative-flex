#!/bin/zsh
set -euo pipefail
export LC_ALL=C

if (( $# != 3 )); then
    print -u2 'Usage: validate-distribution-profile.sh APP_INFO_PLIST DECODED_PROFILE_PLIST SIGNING_CERTIFICATE_SHA1'
    exit 2
fi

info=$1
profile=$2
identity=$3
entitlements="${0:A:h:h}/Resources/DistributionEntitlements.plist"
plist() {
    /usr/libexec/PlistBuddy -c "Print :$1" "$2"
}

expected_app_id=$(plist com.apple.application-identifier "$entitlements")
expected_team=$(plist com.apple.developer.team-identifier "$entitlements")
bundle=$(plist CFBundleIdentifier "$info")
app_id=$(plist Entitlements:com.apple.application-identifier "$profile")
team=$(plist Entitlements:com.apple.developer.team-identifier "$profile")
if [[ "$bundle" != "${expected_app_id#*.}" || "$app_id" != "$expected_app_id" ||
      "$team" != "$expected_team" || "$(plist Platform:0 "$profile")" != OSX ||
      "$(plist ProvisionsAllDevices "$profile")" != true ]]; then
    print -u2 'The Developer ID profile must preserve the official NXNative Flex Keychain identity.'
    exit 1
fi

expires=$(/usr/bin/plutil -extract ExpirationDate raw -expect date -o - "$profile")
now=$(/bin/date -u '+%Y-%m-%dT%H:%M:%SZ')
if [[ "$expires" != ????-??-??T??:??:??Z || "$expires" < "$now" || "$expires" == "$now" ]]; then
    print -u2 'The Developer ID profile is expired or has an invalid expiration date.'
    exit 1
fi

certificate=$(/usr/bin/plutil -extract DeveloperCertificates.0 raw -o - "$profile" |
    /usr/bin/base64 -D | /usr/bin/shasum | /usr/bin/awk '{print $1}')
if [[ "${certificate:u}" != "${identity:u}" ]]; then
    print -u2 'The Developer ID profile does not match the requested signing certificate.'
    exit 1
fi
