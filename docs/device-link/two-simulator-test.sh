#!/bin/zsh
# The device link between two running copies of the app.
#
# One Simulator shares its model ("the Mac"), a second one pairs with it
# through the code and asks ("the iPhone"). They are separate processes
# with their own data and Keychain, and talk over a real TCP connection
# on this Mac. Each writes what happened to
# Documents/device-link-test.json (see DeviceLinkDebug.swift); this script
# prints both files.
#
#   two-simulator-test.sh <app> <serving-sim> <asking-sim> [pair|drop] [bonjour|direct]
#
#   pair    fresh pairing with the code, a question through the engine and
#           once more through the chat itself (default)
#   drop    the two are already paired: reconnect without a code, then the
#           serving app is killed in the middle of the answer
#
#   bonjour the asking copy finds the serving one with Bonjour (default)
#   direct  it is told the port instead. macOS applies its own Local
#           Network privacy to Simulator apps: until "AiGoodbye" is allowed
#           under System Settings > Privacy & Security > Local Network on
#           this Mac, two Simulators cannot find each other, and the
#           serving copy reports "hiddenFromOtherDevices". Everything after
#           discovery is the same in both modes.
#
# What this cannot show: a real Mac and a real iPhone on Wi-Fi, the Local
# Network permission question on iOS (the Simulator has none), and a real
# model (the Simulator's engine is the canned echo).

set -u
APP="$1"; SERVING="$2"; ASKING="$3"; MODE="${4:-pair}"; FIND="${5:-bonjour}"
BUNDLE=com.aigoodbye.AIGoodbye
CODE=481516
NAME="Mac in Lindau"
# As the UI tests do: the terms and the setup screen are not what is tested.
PAST_ONBOARDING=(-hasAcceptedTerms YES -hasSeenSetup YES)

report() { echo "$(xcrun simctl get_app_container "$1" $BUNDLE data)/Documents/device-link-test.json"; }
field() { python3 -c "import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], ''))" "$1" "$2" 2>/dev/null; }
wait_for() { # file, field, tries
  for i in $(seq 1 "$3"); do
    [[ -n "$(field "$1" "$2")" ]] && return 0
    sleep 0.5
  done
  return 1
}

for SIM in "$SERVING" "$ASKING"; do
  xcrun simctl bootstatus "$SIM" -b > /dev/null 2>&1
  xcrun simctl terminate "$SIM" $BUNDLE > /dev/null 2>&1
done
if [[ "$MODE" == pair ]]; then
  # A fresh pairing needs two devices that have never met.
  for SIM in "$SERVING" "$ASKING"; do xcrun simctl uninstall "$SIM" $BUNDLE > /dev/null 2>&1; done
fi
for SIM in "$SERVING" "$ASKING"; do xcrun simctl install "$SIM" "$APP" || exit 1; done
SERVED="$(report "$SERVING")"; ASKED="$(report "$ASKING")"
rm -f "$SERVED" "$ASKED"

if [[ "$MODE" == pair ]]; then
  SIMCTL_CHILD_AIG_LINK_SERVE=1 SIMCTL_CHILD_AIG_LINK_NAME="$NAME" SIMCTL_CHILD_AIG_LINK_CODE=$CODE \
    xcrun simctl launch "$SERVING" $BUNDLE $PAST_ONBOARDING > /dev/null
else
  # No code this time, and a slow answer so there is time to cut it.
  SIMCTL_CHILD_AIG_LINK_SERVE=1 SIMCTL_CHILD_AIG_LINK_NAME="$NAME" SIMCTL_CHILD_AIG_SIM_SLOW_ECHO=1 \
    xcrun simctl launch "$SERVING" $BUNDLE $PAST_ONBOARDING > /dev/null
fi
wait_for "$SERVED" port 240 || { echo "the serving copy never started listening"; cat "$SERVED"; exit 1; }

ENDPOINT=""
[[ "$FIND" == direct ]] && ENDPOINT="$(field "$SERVED" port):$(field "$SERVED" tag)"

if [[ "$MODE" == pair ]]; then
  SIMCTL_CHILD_AIG_LINK_PAIR_CODE=$CODE SIMCTL_CHILD_AIG_LINK_PEER="$NAME" SIMCTL_CHILD_AIG_LINK_NAME="Mara's iPhone" \
    SIMCTL_CHILD_AIG_LINK_ASK="Where is Bregenz?" \
    SIMCTL_CHILD_AIG_LINK_CHAT_ASK="Write two lines about a quiet morning by the lake." \
    SIMCTL_CHILD_AIG_LINK_ENDPOINT="$ENDPOINT" \
    xcrun simctl launch "$ASKING" $BUNDLE $PAST_ONBOARDING > /dev/null
else
  SIMCTL_CHILD_AIG_LINK_PAIR_CODE=000000 SIMCTL_CHILD_AIG_LINK_PEER="$NAME" SIMCTL_CHILD_AIG_LINK_NAME="Mara's iPhone" \
    SIMCTL_CHILD_AIG_LINK_ASK="Tell me about Lindau." \
    SIMCTL_CHILD_AIG_LINK_ENDPOINT="$ENDPOINT" \
    xcrun simctl launch "$ASKING" $BUNDLE $PAST_ONBOARDING > /dev/null
  wait_for "$ASKED" firstSnapshot 400
  sleep 2
  echo "-- killing the serving app mid-answer"
  xcrun simctl terminate "$SERVING" $BUNDLE
fi

wait_for "$ASKED" done 600
echo "== serving side"; cat "$SERVED" 2>/dev/null; echo
echo "== asking side"; cat "$ASKED" 2>/dev/null; echo
