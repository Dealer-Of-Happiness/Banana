#!/bin/zsh
#
#  mac-trial.sh
#  Runs and tests the Mac app (Mac Catalyst) on a developer's Mac without
#  touching the AiGoodbye that is installed there.
#
#  Why this exists: a sandboxed Mac build with the bundle identifier
#  com.aigoodbye.AIGoodbye is given the SAME sandbox container as the
#  installed AiGoodbye (measured on macOS 27: the home folder of such a
#  build was the installed app's, with its chats and models). Running a
#  Debug build, or the unit tests hosted in it, therefore opens the real
#  chats, upgrades their store and, with AIG_DEMO=1, writes sample chats
#  into it. This script makes a copy of the built app under another
#  identifier, signed ad hoc, which gets a container of its own.
#
#  The copy differs from the real build in what depends on the identity:
#  no App Group, no iCloud container, no keychain group, no extensions.
#  (The one unit test that writes to the keychain fails in it.)
#
#  Usage, after a Debug build for 'platform=macOS,variant=Mac Catalyst'
#  with -derivedDataPath <dd>:
#
#    mac-trial.sh make <dd>/Build/Products      copy and re-sign the app
#    mac-trial.sh run [NAME=VALUE ...]          launch it (AIG_DEMO=1 ...)
#    mac-trial.sh do "shot chat" "settings"     see App/MacDebugRemote.swift
#    mac-trial.sh test <dd>/Build/Products      unit tests hosted in the copy
#    mac-trial.sh quit
#
#  Pictures and dumps land in $TRIAL/out. A read-only folder of models
#  can be lent to the copy with MODELS=/path/to/models before `make`
#  and AIG_MODELS_DIR=/path/to/models at `run`.
#

set -e
TRIAL=${TRIAL:-/tmp/aig-mac-trial}
APP=$TRIAL/Debug-maccatalyst/AIGoodbye.app
OUT=$TRIAL/out
IDENTIFIER=com.aigoodbye.AIGoodbye.mactrial

entitlements() {
    # $1: the one path outside the container the copy may read.
    cat > $TRIAL/trial.entitlements <<EOT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.network.client</key><true/>
<key>com.apple.security.network.server</key><true/>
<key>com.apple.security.device.audio-input</key><true/>
<key>com.apple.security.device.camera</key><true/>
<key>com.apple.security.files.user-selected.read-write</key><true/>
<key>com.apple.security.get-task-allow</key><true/>
<key>com.apple.security.temporary-exception.files.absolute-path.read-only</key><array><string>$1</string></array>
<key>com.apple.security.temporary-exception.files.absolute-path.read-write</key><array><string>/private$OUT/</string></array>
<key>com.apple.security.temporary-exception.mach-lookup.global-name</key><array><string>com.apple.testmanagerd</string><string>com.apple.dt.testmanagerd.runner</string><string>com.apple.coresymbolicationd</string></array>
</dict></plist>
EOT
}

make() {
    local products=$1
    [ -d "$products/Debug-maccatalyst/AIGoodbye.app" ] || { echo "No Mac build in $products"; exit 1; }
    quit
    rm -rf $TRIAL/Debug-maccatalyst
    mkdir -p $TRIAL/Debug-maccatalyst $OUT
    cp -R "$products/Debug-maccatalyst/AIGoodbye.app" $TRIAL/Debug-maccatalyst/
    # The extensions and the profile belong to the real identifier, and
    # the URL scheme would compete with the installed app's.
    rm -rf $APP/Contents/PlugIns/*.appex $APP/Contents/embedded.provisionprofile
    plutil -replace CFBundleIdentifier -string $IDENTIFIER $APP/Contents/Info.plist
    plutil -remove CFBundleURLTypes $APP/Contents/Info.plist 2>/dev/null || true
    entitlements "${2:-${MODELS:-/var/empty}/}"
    for library in $APP/Contents/MacOS/*.dylib(N); do codesign -f -s - "$library"; done
    if [ -d $APP/Contents/PlugIns/AIGoodbyeTests.xctest ]; then
        codesign -f -s - $APP/Contents/PlugIns/AIGoodbyeTests.xctest
    fi
    codesign -f -s - --entitlements $TRIAL/trial.entitlements $APP
    codesign -dv $APP 2>&1 | grep -E "^Identifier"
}

run() {
    quit
    rm -f $OUT/commands.txt $OUT/commands.done
    local arguments=(--env AIG_REMOTE_DIR=/private$OUT)
    for pair in "$@"; do arguments+=(--env "$pair"); done
    open -n $APP "${arguments[@]}" --stdout $OUT/stdout.log --stderr $OUT/stderr.log \
        --args -hasAcceptedTerms YES -hasSeenSetup YES
}

# Hands lines to the running copy and waits until it has carried them out.
do_lines() {
    rm -f $OUT/commands.done
    printf '%s\n' "$@" > $OUT/commands.tmp
    mv $OUT/commands.tmp $OUT/commands.txt
    for attempt in {1..600}; do
        [ -f $OUT/commands.done ] && return 0
        sleep 0.5
    done
    echo "The app did not answer"; exit 1
}

tests() {
    local products=$1
    # The test host reads Xcode's test libraries: read-only everywhere,
    # as Xcode's own Debug signing allows.
    make "$products" /
    python3 - "$products" $TRIAL <<'PY'
import glob, plistlib, sys
products, trial = sys.argv[1], sys.argv[2]
source = glob.glob(products + "/*macosx*.xctestrun")[0]
run = plistlib.load(open(source, "rb"))
for configuration in run["TestConfigurations"]:
    targets = [t for t in configuration["TestTargets"] if t["BlueprintName"] == "AIGoodbyeTests"]
    for target in targets:
        target["TestHostBundleIdentifier"] = "com.aigoodbye.AIGoodbye.mactrial"
        target["DependentProductPaths"] = [
            p for p in target["DependentProductPaths"] if "iphoneos" not in p and "appex" not in p
        ]
    configuration["TestTargets"] = targets
run["CodeCoverageBuildableInfos"] = []
plistlib.dump(run, open(trial + "/mac.xctestrun", "wb"))
PY
    xcodebuild test-without-building -xctestrun $TRIAL/mac.xctestrun \
        -destination 'platform=macOS,variant=Mac Catalyst' \
        -only-testing:AIGoodbyeTests -parallel-testing-enabled NO
}

quit() {
    pkill -f "$TRIAL/Debug-maccatalyst/AIGoodbye.app" 2>/dev/null || true
    sleep 1
}

case "$1" in
    make) make "$2" ;;
    run) shift; run "$@" ;;
    do) shift; do_lines "$@" ;;
    test) tests "$2" ;;
    quit) quit ;;
    *) sed -n '2,36p' "$0"; exit 1 ;;
esac
