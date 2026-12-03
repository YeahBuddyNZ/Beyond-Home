#!/bin/bash
# Archives the Beyond Home phone app and uploads it to TestFlight. Upload only: nothing is
# submitted to App Review and no tester is added. Run on the Mac:
#   bash scripts/testflight.sh
# Signs in with an App Store Connect API key: ~/.appstoreconnect/private_keys/AuthKey_<KEYID>.p8
# (or ASC_KEY_PATH), with the issuer id from ASC_ISSUER_ID or ~/.appstoreconnect/issuer_id.
# Each build number is the date and time, which App Store Connect needs.
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
team="${BEYOND_TEAM_ID:-RJNT8XCCU9}"

# The App Store Connect API key. Nothing about it is kept in the repo.
key="${ASC_KEY_PATH:-}"
if [ -z "$key" ]; then
    keys=("$HOME"/.appstoreconnect/private_keys/AuthKey_*.p8)
    [ -f "${keys[0]}" ] && [ "${#keys[@]}" -eq 1 ] && key="${keys[0]}"
fi
issuer="${ASC_ISSUER_ID:-}"
[ -z "$issuer" ] && [ -f "$HOME/.appstoreconnect/issuer_id" ] && issuer="$(tr -d '[:space:]' < "$HOME/.appstoreconnect/issuer_id")"
if [ ! -f "$key" ] || [ -z "$issuer" ]; then
    echo "Set ASC_KEY_PATH (needed when there is more than one key) and ASC_ISSUER_ID or ~/.appstoreconnect/issuer_id." >&2
    exit 1
fi
key_id="${ASC_KEY_ID:-$(basename "$key" .p8 | sed 's/^AuthKey_//')}"
auth=(-authenticationKeyPath "$key" -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer")

# archive_and_upload <project> <name>
archive_and_upload() {
    local project="$1" name="$2"
    local build out
    build="$(date +%Y%m%d%H%M)"
    out="$root/build/testflight/$name"
    rm -rf "$out"
    mkdir -p "$out"

    xcodebuild archive \
        -project "$project" \
        -scheme App \
        -configuration Release \
        -destination 'generic/platform=iOS' \
        -archivePath "$out/$name.xcarchive" \
        -derivedDataPath "$out/derived" \
        -allowProvisioningUpdates "${auth[@]}" \
        DEVELOPMENT_TEAM="$team" \
        CURRENT_PROJECT_VERSION="$build" \
        -quiet

    cat > "$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>app-store-connect</string>
    <key>destination</key><string>upload</string>
    <key>teamID</key><string>$team</string>
    <key>signingStyle</key><string>automatic</string>
    <key>uploadSymbols</key><true/>
    <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

    xcodebuild -exportArchive \
        -archivePath "$out/$name.xcarchive" \
        -exportOptionsPlist "$out/ExportOptions.plist" \
        -exportPath "$out/export" \
        -allowProvisioningUpdates "${auth[@]}"

    rm -rf "$out/derived"
    echo "Uploaded $name build $build. It shows in TestFlight once Apple finishes processing."
}

# The same steps as app/ios/App/ci_scripts/ci_post_clone.sh.
(cd beyond_home/web && npm ci --no-audit --no-fund && npm run build:phone)
(cd app && npm ci --no-audit --no-fund && npx cap sync ios)
# cap sync writes Ionic's capacitor-swift-pm URL; we build against our fork, as Xcode Cloud does.
sed -i '' 's#github.com/ionic-team/capacitor-swift-pm#github.com/YeahBuddyNZ/capacitor-swift-pm#' app/ios/App/CapApp-SPM/Package.swift

archive_and_upload app/ios/App/App.xcodeproj home
