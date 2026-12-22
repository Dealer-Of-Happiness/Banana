#!/bin/zsh
# The screens of design package B (first run, Setup's three pages, the side
# menu and the sheets it opens, a project), photographed without a UI test:
# the app is started on a screen by launch arguments and `simctl io` takes
# the picture. A companion to design-quickshots.sh, which has the fourteen
# main screens of the whole app; this one reaches the pages of package B
# that need a tap there, through debug-only switches in the app:
#
#   AIG_SETUP_STEP=suggestion|models         (SetupView)
#   AIG_MENU_OPEN=search|project|new-project|move   (SideMenuView)
#   AIG_SEARCH_QUERY=<word>                   (ChatSearchView)
#   AIG_PROJECT_OPEN=preview|instructions     (ProjectView)
#
#   design-quickshots-b.sh <simulator-id> <tag> [--dark] [--lang de] \
#       [--size UICTContentSizeCategoryAccessibilityXXXL] [--out DIR] [--wait SECONDS] \
#       [--app PATH/AIGoodbye.app]
#
# Pictures are named like the tour's: <tag>-first-01-terms.png.
# Scrolled pages, menus and alerts still need the tour (design-tour.sh).
set -u
SIM="$1"; TAG="$2"; shift 2
OUT=/tmp/aig/design/after-b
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
SETUP=(-hasAcceptedTerms YES -hasSeenSetup NO -lastConversationId $NOCHAT)
shot first-01-terms $WAIT AIG_FORCE_NO_AI=1 -- -hasAcceptedTerms NO -hasSeenSetup NO
shot first-03-setup $WAIT AIG_FORCE_NO_AI=1 AIG_MEMORY_LIMIT_GB=6.3 -- $SETUP
shot first-05-setup-suggestion $WAIT AIG_FORCE_NO_AI=1 AIG_MEMORY_LIMIT_GB=6.3 AIG_SETUP_STEP=suggestion -- $SETUP
shot first-07-setup-other-models $WAIT AIG_FORCE_NO_AI=1 AIG_MEMORY_LIMIT_GB=6.3 AIG_SETUP_STEP=models -- $SETUP
shot menu-01 $WAIT AIG_OPEN_MENU=1 -- $IN -showSidebar YES -lastConversationId $SUNDAY
shot empty-02-menu $WAIT AIG_DEMO=0 AIG_OPEN_MENU=1 -- $IN -showSidebar YES -lastConversationId $NOCHAT
shot search-01-start $((WAIT + 2)) AIG_OPEN_MENU=1 AIG_MENU_OPEN=search -- $IN -lastConversationId $SUNDAY
shot search-02-results $((WAIT + 3)) AIG_OPEN_MENU=1 AIG_MENU_OPEN=search AIG_SEARCH_QUERY=$WORD -- $IN -lastConversationId $SUNDAY
shot menu-04-move-to-project $((WAIT + 2)) AIG_OPEN_MENU=1 AIG_MENU_OPEN=move -- $IN -lastConversationId $SUNDAY
shot project-01-new $((WAIT + 2)) AIG_OPEN_MENU=1 AIG_MENU_OPEN=new-project -- $IN -lastConversationId $SUNDAY
shot project-02 $((WAIT + 2)) AIG_OPEN_MENU=1 AIG_MENU_OPEN=project -- $IN -lastConversationId $SUNDAY
shot project-05-preview $((WAIT + 3)) AIG_OPEN_MENU=1 AIG_MENU_OPEN=project AIG_PROJECT_OPEN=preview -- $IN -lastConversationId $SUNDAY
shot project-07-instructions $((WAIT + 3)) AIG_OPEN_MENU=1 AIG_MENU_OPEN=project AIG_PROJECT_OPEN=instructions -- $IN -lastConversationId $SUNDAY

xcrun simctl terminate "$SIM" "$BUNDLE" > /dev/null 2>&1
xcrun simctl ui "$SIM" appearance light 2>/dev/null
xcrun simctl status_bar "$SIM" clear 2>/dev/null
echo "pictures: $(ls "$OUT" | grep -c "^$TAG-") in $OUT"
