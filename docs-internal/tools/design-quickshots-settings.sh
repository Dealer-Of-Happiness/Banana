#!/bin/zsh
# Settings and every screen under it, the recordings list and the Memory
# screen with enough notes for its search field, photographed without a UI
# test (see design-quickshots.sh for how, and for the options): the app is
# started with Settings open on one of its screens (AIG_MENU_OPEN=settings,
# AIG_SETTINGS_SCREEN=<screen>) and `simctl io` takes the picture.
#
#   design-quickshots-settings.sh <simulator-id> <tag> [--dark] [--lang de] \
#       [--size UICTContentSizeCategoryAccessibilityXXXL] [--out DIR] [--wait SECONDS] \
#       [--app PATH/AIGoodbye.app]
#
# The sample content is written on the first launch of an install: for the
# Memory screen's search field (AIG_DEMO_MANY_NOTES) start from a new
# install (`xcrun simctl uninstall <simulator-id> com.aigoodbye.AIGoodbye`).
set -u
SIM="$1"; TAG="$2"; shift 2
OUT=/tmp/aig/design/after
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
NOCHAT=D0000000-0000-4000-8000-0000000000FF
case "$LANGUAGE" in
  de) WORD=Lissabon ;;
  ja) WORD=リスボン ;;
  *) WORD=Lisbon ;;
esac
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
# AIG_DEMO=0 among the variables starts the app without the sample content.
shot() {
  local name="$1" wait="$2"; shift 2
  local -a environment
  environment=(SIMCTL_CHILD_AIG_DEMO=1 SIMCTL_CHILD_AIG_DEMO_LANG="$LANGUAGE")
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do
    if [ "$1" = "AIG_DEMO=0" ]; then environment=(); else environment+=("SIMCTL_CHILD_$1"); fi
    shift
  done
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
OPEN=(AIG_OPEN_MENU=1 AIG_MENU_OPEN=settings AIG_DEMO_MANY_NOTES=1 AIG_FORCE_NO_AI=1 AIG_MEMORY_LIMIT_GB=6.3)
shot settings-01 $((WAIT + 2)) $OPEN -- $IN -lastConversationId $SUNDAY
n=10
for screen in models devices personas memory library voice siri advanced privacy data about; do
  shot settings-$n-$screen $((WAIT + 4)) $OPEN AIG_SETTINGS_SCREEN=$screen -- $IN -lastConversationId $SUNDAY
  n=$((n + 1))
done
shot recordings-01-list $((WAIT + 2)) AIG_OPEN_MENU=1 AIG_MENU_OPEN=recordings -- $IN -lastConversationId $SUNDAY

xcrun simctl terminate "$SIM" "$BUNDLE" > /dev/null 2>&1
xcrun simctl ui "$SIM" appearance light 2>/dev/null
xcrun simctl status_bar "$SIM" clear 2>/dev/null
echo "pictures: $(ls "$OUT" | grep -c "^$TAG-") in $OUT"
