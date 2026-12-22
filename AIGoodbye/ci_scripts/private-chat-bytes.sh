#!/bin/zsh
#
#  private-chat-bytes.sh
#  Proves on the real app process that a private chat leaves no bytes.
#
#  A Debug build is launched with a marker nobody else could have written
#  (App: Views/Chat/PrivateChatProbe.swift). The app opens a private chat
#  with the marker in a message, a hidden prompt, an answer and its
#  sources, the title, an archived branch, the names and the text of two
#  documents, and a draft in the composer, and leaves the chat open. Then:
#
#    1. every file of the app's container (and of its app group's folder,
#       where the store is on iOS) is read for the marker while the
#       chat is open: only the attached documents may have it (they are
#       files because the chat reads them as files), never the store;
#    2. the process is killed (SIGKILL), as a crash would end it;
#    3. the container is read again;
#    4. the app is started again, and when its launch clean-up has run the
#       container is read a third time: the marker must be nowhere.
#
#  A second marker goes into an ordinary chat and must be found each time.
#
#  Usage:
#    private-chat-bytes.sh sim <simulator id> <dd>/Build/Products
#        an iPhone or iPad simulator, with a Debug-iphonesimulator build
#    private-chat-bytes.sh mac <dd>/Build/Products
#        Mac Catalyst, in the isolated copy made by mac-trial.sh (set TRIAL
#        and AIG_TRIAL_IDENTIFIER as for that script)
#
#  Exit status 0 when all three reads are as they should be.
#

set -e
HERE="${0:A:h}"
MODE=$1
BUNDLE=com.aigoodbye.AIGoodbye
MARKER=ZQXKILL$(uuidgen | tr -d - | cut -c1-20)
CONTROL=ZQXKEEP$(uuidgen | tr -d - | cut -c1-20)

# Files under the app's folders ($ROOTS) that contain $1, as UTF-8 or
# UTF-16, one per line, relative to the folder they are in.
scan() {
    python3 - "$1" "${ROOTS[@]}" <<'PY'
import os, sys
marker, roots = sys.argv[1], sys.argv[2:]
needles = [marker.encode("utf-8"), marker.encode("utf-16-le"), marker.encode("utf-16-be")]
for root in roots:
    for folder, _, names in os.walk(root):
        for name in names:
            path = os.path.join(folder, name)
            try:
                data = open(path, "rb").read()
            except OSError:
                continue
            if any(needle in data for needle in needles):
                print(os.path.relpath(path, root))
PY
}

# Waits until the app has written its "ready" flag under $1.
wait_ready() {
    for attempt in {1..1200}; do
        [ -n "$(find "$1" -name private-chat-probe-ready 2>/dev/null | head -1)" ] && return 0
        sleep 0.5
    done
    echo "FAILED: the app did not write the private chat"; exit 1
}

case "$MODE" in
sim)
    SIM=$2
    APP="$3/Debug-iphonesimulator/AIGoodbye.app"
    [ -d "$APP" ] || { echo "No simulator build in $3"; exit 1; }
    xcrun simctl bootstatus $SIM -b > /dev/null
    xcrun simctl install $SIM "$APP"
    launch() {
        SIMCTL_CHILD_AIG_TEST_PRIVATE_MARKER=$1 SIMCTL_CHILD_AIG_TEST_PRIVATE_CONTROL=$2 \
            xcrun simctl launch --terminate-running-process $SIM $BUNDLE -hasAcceptedTerms YES -hasSeenSetup YES \
            | sed -n 's/.*: \([0-9][0-9]*\)$/\1/p'
    }
    PID=$(launch $MARKER $CONTROL)
    DATA=$(xcrun simctl get_app_container $SIM $BUNDLE data)
    # The store is in the app group's folder on iOS (the widgets and the
    # share extension read it), so that is read too.
    ROOTS=("$DATA" ${(f)"$(xcrun simctl get_app_container $SIM $BUNDLE groups 2>/dev/null | cut -f2)"})
    stop() { xcrun simctl terminate $SIM $BUNDLE 2>/dev/null || true; }
    ;;
mac)
    PRODUCTS=$2
    TRIAL=${TRIAL:-/tmp/aig-mac-trial}
    IDENTIFIER=${AIG_TRIAL_IDENTIFIER:-com.aigoodbye.AIGoodbye.mactrial}
    $HERE/mac-trial.sh make "$PRODUCTS" > /dev/null
    launch() {
        $HERE/mac-trial.sh run AIG_TEST_PRIVATE_MARKER=$1 AIG_TEST_PRIVATE_CONTROL=$2
        for attempt in {1..120}; do
            pgrep -f "$TRIAL/Debug-maccatalyst/AIGoodbye.app" | head -1 | grep -q . && break
            sleep 0.5
        done
        pgrep -f "$TRIAL/Debug-maccatalyst/AIGoodbye.app" | head -1
    }
    PID=$(launch $MARKER $CONTROL)
    DATA="$HOME/Library/Containers/$IDENTIFIER/Data"
    # The isolated copy has no app group: everything is in its container.
    ROOTS=("$DATA")
    stop() { $HERE/mac-trial.sh quit; }
    ;;
*)
    sed -n '2,33p' "$0"; exit 1 ;;
esac

[ -n "$PID" ] || { echo "FAILED: the app did not start"; exit 1; }
echo "read: ${ROOTS[@]}"
wait_ready "$DATA"
RESULT=0

# What may hold the marker while the chat exists: the documents attached in
# it (their text and their name), nothing else.
allowed() { grep -v "AiGoodbyeDocs/" || true; }

echo "1. while the private chat is open (process $PID)"
OPEN=$(scan $MARKER)
echo "$OPEN" | sed 's/^/     has the marker: /'
if [ -n "$(echo "$OPEN" | allowed)" ]; then echo "   FAILED: the marker is outside the attached documents"; RESULT=1; fi
if [ -z "$(scan $CONTROL)" ]; then echo "   FAILED: the ordinary chat's marker was not found (the read proves nothing)"; RESULT=1; fi

echo "2. after the process was killed"
kill -9 $PID
sleep 2
KILLED=$(scan $MARKER)
echo "$KILLED" | sed 's/^/     has the marker: /'
if [ -n "$(echo "$KILLED" | allowed)" ]; then echo "   FAILED: the marker is outside the attached documents"; RESULT=1; fi

echo "3. after the next launch and its clean-up"
PID=$(launch "" "")
LEFT=x
for attempt in {1..60}; do
    sleep 1
    LEFT=$(scan $MARKER)
    [ -z "$LEFT" ] && break
done
if [ -n "$LEFT" ]; then
    echo "$LEFT" | sed 's/^/     STILL has the marker: /'
    echo "   FAILED: the marker is still on disk"; RESULT=1
else
    echo "     the marker is in no file"
fi
if [ -z "$(scan $CONTROL)" ]; then echo "   FAILED: the ordinary chat is gone"; RESULT=1; fi
stop

[ $RESULT = 0 ] && echo "PASSED: nothing of the private chat is left ($MARKER)" || echo "FAILED"
exit $RESULT
