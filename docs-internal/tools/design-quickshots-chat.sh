#!/bin/zsh
# The chat's states that can be opened by launch arguments alone,
# photographed without a UI test (see design-quickshots.sh, which does the
# same for the app's main screens). These are the states of the chat that
# came with 4.0 and that the tour does not reach without many taps: an
# answer with sources and versions, a message with several attachments, a
# long chat with its summary marker, the notices above the composer, the
# composer with attachments and with the keyboard up, an offer to remember.
#
#   design-quickshots-chat.sh <simulator-id> <tag> [--dark] [--lang de] \
#       [--size UICTContentSizeCategoryAccessibilityXXXL] [--out DIR] [--wait SECONDS] \
#       [--only name,name] [--app PATH/AIGoodbye.app]
#
# The app must be installed on the simulator, or pass --app. Pictures are
# named <tag>-<name>.png. The sample chats are made by the app itself
# (AIG_TEST_CHAT_UI=1, see Views/Chat/ChatUITestContent.swift); they are
# deleted and made again at every such launch.
set -u
SIM="$1"; TAG="$2"; shift 2
OUT=/tmp/aig/design/after
APPEARANCE=light; LANGUAGE=en; SIZE=""; WAIT=6; ONLY=""; APP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --dark) APPEARANCE=dark; shift ;;
    --lang) LANGUAGE="$2"; shift 2 ;;
    --size) SIZE="$2"; shift 2 ;;
    --wait) WAIT="$2"; shift 2 ;;
    --only) ONLY="$2"; shift 2 ;;
    --app) APP="$2"; shift 2 ;;
    *) echo "unknown option $1"; exit 2 ;;
  esac
done
BUNDLE=com.aigoodbye.AIGoodbye
SUNDAY=D0000000-0000-4000-8000-000000000001
LEASE=D0000000-0000-4000-8000-000000000003
NOCHAT=D0000000-0000-4000-8000-0000000000FF
SOURCES=C0000000-0000-4000-8000-000000000001
LONG=C0000000-0000-4000-8000-000000000002
mkdir -p "$OUT"

xcrun simctl boot "$SIM" 2>/dev/null
xcrun simctl bootstatus "$SIM" -b > /dev/null 2>&1
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 2>/dev/null
xcrun simctl ui "$SIM" appearance "$APPEARANCE" 2>/dev/null
[ -n "$APP" ] && xcrun simctl install "$SIM" "$APP"
# `simctl ui appearance` does not reach apps on every runtime; the sample
# chats' launches darken the app's own windows as well.
DARK=()
[ "$APPEARANCE" = dark ] && DARK=(AIG_TEST_CHAT_UI_DARK=1)

# shot <name> <seconds to wait> <ENV=value ...> -- <launch arguments ...>
shot() {
  local name="$1" wait="$2"; shift 2
  if [ -n "$ONLY" ] && [[ ",$ONLY," != *",$name,"* ]]; then return; fi
  local -a environment
  environment=(SIMCTL_CHILD_AIG_DEMO_LANG="$LANGUAGE")
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do environment+=("SIMCTL_CHILD_$1"); shift; done
  [ $# -gt 0 ] && shift
  local -a arguments
  arguments=(-AppleLanguages "($LANGUAGE)" -AppleLocale "${LANGUAGE//-/_}" -hasAcceptedTerms YES -hasSeenSetup YES)
  [ -n "$SIZE" ] && arguments+=(-UIPreferredContentSizeCategoryName "$SIZE")
  arguments+=("$@")
  xcrun simctl terminate "$SIM" "$BUNDLE" > /dev/null 2>&1
  env "${environment[@]}" xcrun simctl launch "$SIM" "$BUNDLE" "${arguments[@]}" > /dev/null 2>&1
  sleep "$wait"
  xcrun simctl io "$SIM" screenshot "$OUT/$TAG-$name.png" > /dev/null 2>&1
  echo "$TAG-$name"
}

CHAT=(AIG_TEST_CHAT_UI=1 AIG_FORCE_NO_AI=1 $DARK)
shot chat-01-text-top $WAIT AIG_DEMO=1 AIG_DEMO_TOP=1 -- -lastConversationId $SUNDAY
shot chat-02-text-end $WAIT AIG_DEMO=1 -- -lastConversationId $SUNDAY
shot chat-03-document $WAIT AIG_DEMO=1 AIG_DEMO_TOP=1 -- -lastConversationId $LEASE
shot empty-01-chat $WAIT AIG_DEMO=1 -- -lastConversationId $NOCHAT
shot chat-20-sources $WAIT $CHAT -- -lastConversationId $SOURCES
shot chat-21-sources-top $WAIT $CHAT AIG_DEMO_TOP=1 -- -lastConversationId $SOURCES
shot chat-22-long $WAIT $CHAT -- -lastConversationId $LONG
shot chat-23-notices $((WAIT + 2)) $CHAT AIG_TEST_CHAT_UI_WARNING=1 -- -lastConversationId $SOURCES
shot composer-10-attachments $((WAIT + 3)) $CHAT AIG_TEST_CHAT_UI_ATTACH=3,2 -- -lastConversationId $SOURCES
shot composer-11-keyboard $((WAIT + 3)) $CHAT AIG_TEST_CHAT_UI_FOCUS=1 -- -lastConversationId $SOURCES
# New facts each time: one already remembered is not offered again. Two
# of them, because the launch that sends the message takes the first
# offer (the notice is in the picture) and leaves the second.
shot chat-24-memory-offer $((WAIT + 10)) $CHAT \
  "AIG_TEST_CHAT_UI_SEND=I live in Unterdorf$RANDOM and I work at the harbour office in Oberdorf$RANDOM." \
  AIG_TEST_CHAT_UI_GAP=60 -- -lastConversationId $NOCHAT

xcrun simctl terminate "$SIM" "$BUNDLE" > /dev/null 2>&1
xcrun simctl ui "$SIM" appearance light 2>/dev/null
xcrun simctl status_bar "$SIM" clear 2>/dev/null
echo "pictures: $(ls "$OUT" | grep -c "^$TAG-") in $OUT"
