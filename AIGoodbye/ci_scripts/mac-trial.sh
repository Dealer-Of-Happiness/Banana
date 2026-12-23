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
#    mac-trial.sh run [NAME=VALUE ...]          launch it (AIG_DEMO=1 ...);
#                                               TRIAL_ARGS="-AppleLanguages (de)"
#                                               adds launch arguments
#    mac-trial.sh do "shot chat" "settings"     see App/MacDebugRemote.swift
#    mac-trial.sh test <dd>/Build/Products      unit tests hosted in the copy
#    mac-trial.sh quit
#
#  Pictures and dumps land in $TRIAL/out. A read-only folder of models
#  can be lent to the copy with MODELS=/path/to/models before `make`
#  and AIG_MODELS_DIR=/path/to/models at `run`.
#
#  Two people (or two checks) at once: give each a folder and a
#  container of its own with TRIAL=/tmp/aig-mac-trial-x and
#  AIG_TRIAL_IDENTIFIER=com.aigoodbye.AIGoodbye.mactrial.x. The
#  identifier must begin with com.aigoodbye.AIGoodbye.mactrial: anything
#  else could be the installed app's.
#

set -e
TRIAL=${TRIAL:-/tmp/aig-mac-trial}
APP=$TRIAL/Debug-maccatalyst/AIGoodbye.app
OUT=$TRIAL/out
IDENTIFIER=${AIG_TRIAL_IDENTIFIER:-com.aigoodbye.AIGoodbye.mactrial}
case "$IDENTIFIER" in
    com.aigoodbye.AIGoodbye.mactrial|com.aigoodbye.AIGoodbye.mactrial.*) ;;
    *) echo "REFUSED: '$IDENTIFIER' is not an identifier of an isolated copy."; exit 1 ;;
esac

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

# Stops, and removes the copy, unless it carries the trial identifier and
# an ad hoc signature. A copy that still has the real identifier is the
# installed app as far as macOS is concerned: launched once by mistake (the
# copy was made, the step that renames it failed, and the next command ran
# anyway), it opened the installed app's store, upgraded it and wrote
# sample chats into it. So nothing below starts the copy without asking
# here first.
assert_trial_identity() {
    local bundle=$1
    local plist_identifier signed_identifier team
    plist_identifier=$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist" 2>/dev/null || true)
    signed_identifier=$(codesign -dv "$bundle" 2>&1 | sed -n 's/^Identifier=//p')
    team=$(codesign -dv "$bundle" 2>&1 | sed -n 's/^TeamIdentifier=//p')
    if [ "$plist_identifier" != "$IDENTIFIER" ] || [ "$signed_identifier" != "$IDENTIFIER" ] || [ "$team" != "not set" ]; then
        echo "REFUSED: $bundle is not the isolated copy (identifier '$plist_identifier', signed '$signed_identifier', team '$team'). Removing it."
        rm -rf "$bundle"
        exit 1
    fi
}

make() {
    local products=$1
    [ -d "$products/Debug-maccatalyst/AIGoodbye.app" ] || { echo "No Mac build in $products"; exit 1; }
    quit
    # Built up in a folder of its own and moved into place only when it is
    # renamed, signed and checked: a step that fails leaves no app where
    # `run` looks for one.
    local staging=$TRIAL/staging
    local staged=$staging/AIGoodbye.app
    rm -rf $TRIAL/Debug-maccatalyst $staging
    mkdir -p $staging $OUT
    cp -R "$products/Debug-maccatalyst/AIGoodbye.app" $staging/
    # The extensions and the profile belong to the real identifier, and
    # the URL scheme would compete with the installed app's. (N): a Mac
    # build has no extensions, and no match must not be an error.
    rm -rf $staged/Contents/PlugIns/*.appex(N) $staged/Contents/embedded.provisionprofile
    plutil -replace CFBundleIdentifier -string $IDENTIFIER $staged/Contents/Info.plist
    plutil -remove CFBundleURLTypes $staged/Contents/Info.plist 2>/dev/null || true
    entitlements "${2:-${MODELS:-/var/empty}/}"
    for library in $staged/Contents/MacOS/*.dylib(N); do codesign -f -s - "$library"; done
    if [ -d $staged/Contents/PlugIns/AIGoodbyeTests.xctest ]; then
        codesign -f -s - $staged/Contents/PlugIns/AIGoodbyeTests.xctest
    fi
    codesign -f -s - --entitlements $TRIAL/trial.entitlements $staged
    assert_trial_identity $staged
    mkdir -p $TRIAL/Debug-maccatalyst
    mv $staged $APP
    rmdir $staging
    codesign -dv $APP 2>&1 | grep -E "^Identifier"
}

run() {
    quit
    [ -d $APP ] || { echo "No isolated copy at $APP: run 'make' first"; exit 1; }
    assert_trial_identity $APP
    rm -f $OUT/commands.txt $OUT/commands.done
    local arguments=(--env AIG_REMOTE_DIR=/private$OUT)
    for pair in "$@"; do arguments+=(--env "$pair"); done
    open -n $APP "${arguments[@]}" --stdout $OUT/stdout.log --stderr $OUT/stderr.log \
        --args -hasAcceptedTerms YES -hasSeenSetup YES ${=TRIAL_ARGS}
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
    python3 - "$products" $TRIAL $IDENTIFIER <<'PY'
import glob, plistlib, sys
products, trial, identifier = sys.argv[1], sys.argv[2], sys.argv[3]
source = glob.glob(products + "/*macosx*.xctestrun")[0]
run = plistlib.load(open(source, "rb"))
for configuration in run["TestConfigurations"]:
    targets = [t for t in configuration["TestTargets"] if t["BlueprintName"] == "AIGoodbyeTests"]
    for target in targets:
        target["TestHostBundleIdentifier"] = identifier
        target["DependentProductPaths"] = [
            p for p in target["DependentProductPaths"] if "iphoneos" not in p and "appex" not in p
        ]
    configuration["TestTargets"] = targets
run["CodeCoverageBuildableInfos"] = []
plistlib.dump(run, open(trial + "/mac.xctestrun", "wb"))
PY
    assert_trial_identity $APP
    # ONLY="Suite1 Suite2" runs those suites alone.
    local only=(-only-testing:AIGoodbyeTests)
    if [ -n "$ONLY" ]; then
        only=()
        for suite in ${=ONLY}; do only+=(-only-testing:AIGoodbyeTests/$suite); done
    fi
    xcodebuild test-without-building -xctestrun $TRIAL/mac.xctestrun \
        -destination 'platform=macOS,variant=Mac Catalyst' \
        "${only[@]}" -parallel-testing-enabled NO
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
