#!/bin/zsh
# The screens that can be opened by launch arguments alone, photographed
# without a UI test: the app is started on a screen and `simctl io` takes
# the picture. A dozen pictures in three minutes, for a quick look at
# another appearance, text size, language or device, and for days when the
# Mac is too busy for the UI test runner (the full tour is
# design-tour.sh). Screens that need a tap to reach (Settings, search, a
# project, menus) are not here.
#
#   design-quickshots.sh <simulator-id> <tag> [--dark] [--lang de] \
#       [--size UICTContentSizeCategoryAccessibilityXXXL] [--out DIR] [--wait SECONDS] \
#       [--app PATH/AIGoodbye.app]
#
# The app must be installed on the simulator (any tour or test run does
# it), or pass --app with a built AIGoodbye.app to install it first.
# Pictures are named like the tour's: <tag>-chat-01-text-top.png.
set -u
SIM="$1"; TAG="$2"; shift 2
OUT=/tmp/aig/design/before
APPEARANCE=light; LANGUAGE=en; SIZE=""; WAIT=7; APP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --dark) APPEARANCE=dark; shift ;;
    --lang) LANGUAGE="$2"; shift 2 ;;
    --size) SIZE="$2"; shift 2 ;;
    --wait) WAIT="$2"; shift 2 ;;
    --app) APP="$2"; shift 2 ;;
    *) echo "unknown option $1"; exit 2 ;;
  esac
done
BUNDLE=com.aigoodbye.AIGoodbye
SUNDAY=D0000000-0000-4000-8000-000000000001
JAPANESE=D0000000-0000-4000-8000-000000000002
LEASE=D0000000-0000-4000-8000-000000000003
NOCHAT=D0000000-0000-4000-8000-0000000000FF
mkdir -p "$OUT"

xcrun simctl boot "$SIM" 2>/dev/null
xcrun simctl bootstatus "$SIM" -b > /dev/null 2>&1
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 2>/dev/null
xcrun simctl ui "$SIM" appearance "$APPEARANCE" 2>/dev/null
[ -n "$APP" ] && xcrun simctl install "$SIM" "$APP"
for service in microphone speech-recognition camera photos; do
  xcrun simctl privacy "$SIM" grant "$service" "$BUNDLE" 2>/dev/null
done

# shot <name> <seconds to wait> <ENV=value ...> -- <launch arguments ...>
shot() {
  local name="$1" wait="$2"; shift 2
  local -a environment
  environment=(SIMCTL_CHILD_AIG_DEMO=1 SIMCTL_CHILD_AIG_DEMO_LANG="$LANGUAGE")
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do environment+=("SIMCTL_CHILD_$1"); shift; done
  [ $# -gt 0 ] && shift
  local -a arguments
  arguments=(-AppleLanguages "($LANGUAGE)" -AppleLocale "${LANGUAGE//-/_}")
  [ -n "$SIZE" ] && arguments+=(-UIPreferredContentSizeCategoryName "$SIZE")
  arguments+=("$@")
  xcrun simctl terminate "$SIM" "$BUNDLE" > /dev/null 2>&1
  env "${environment[@]}" xcrun simctl launch "$SIM" "$BUNDLE" "${arguments[@]}" > /dev/null 2>&1
  sleep "$wait"
  xcrun simctl io "$SIM" screenshot "$OUT/$TAG-$name.png" > /dev/null 2>&1
  echo "$TAG-$name"
}

IN=(-hasAcceptedTerms YES -hasSeenSetup YES)
shot first-01-terms $WAIT AIG_FORCE_NO_AI=1 -- -hasAcceptedTerms NO -hasSeenSetup NO
shot first-03-setup $WAIT AIG_FORCE_NO_AI=1 AIG_MEMORY_LIMIT_GB=6.3 -- -hasAcceptedTerms YES -hasSeenSetup NO -lastConversationId $NOCHAT
shot chat-01-text-top $WAIT AIG_DEMO_TOP=1 -- $IN -lastConversationId $SUNDAY
shot chat-02-text-end $WAIT -- $IN -lastConversationId $SUNDAY
shot chat-03-document $WAIT AIG_DEMO_TOP=1 -- $IN -lastConversationId $LEASE
shot chat-04-other-language $WAIT AIG_DEMO_TOP=1 -- $IN -lastConversationId $JAPANESE
shot empty-01-chat $WAIT -- $IN -lastConversationId $NOCHAT
shot menu-01 $WAIT AIG_OPEN_MENU=1 -- $IN -showSidebar YES -lastConversationId $SUNDAY
shot models-01-picker $((WAIT + 3)) AIG_DEMO_OPEN=models AIG_MEMORY_LIMIT_GB=6.3 -- $IN -lastConversationId $SUNDAY
shot voice-02-answer $((WAIT + 5)) AIG_DEMO_OPEN=voice AIG_DEMO_VOICE=1 -- $IN -lastConversationId $SUNDAY
shot recordings-02-detail $((WAIT + 3)) AIG_DEMO_OPEN=recording -- $IN -lastConversationId $SUNDAY
shot translate-01 $((WAIT + 2)) AIG_ROUTE=translate -- $IN -lastConversationId $SUNDAY
shot recorder-01-ready $((WAIT + 2)) AIG_ROUTE=recorder -- $IN -lastConversationId $SUNDAY
shot camera-01-describe $((WAIT + 2)) AIG_ROUTE=describe -- $IN -lastConversationId $SUNDAY

xcrun simctl terminate "$SIM" "$BUNDLE" > /dev/null 2>&1
xcrun simctl ui "$SIM" appearance light 2>/dev/null
xcrun simctl status_bar "$SIM" clear 2>/dev/null
echo "pictures: $(ls "$OUT" | grep -c "^$TAG-") in $OUT"
