#!/bin/zsh
# The raw screens behind the 4.0 App Store screenshots, in every language,
# without a UI test: the app is started on each screen by launch arguments
# and debug-only switches (DemoContent, AIG_DEMO=1), and `simctl io` takes
# the picture. One fresh install per language, so the sample content is
# written again in that language.
#
#   shots400.sh <simulator-id> <iphone|ipad> <output folder> <app> <language ...>
#
# <app> is the Debug build for the Simulator (…/Debug-iphonesimulator/AIGoodbye.app).
# Languages are the store's locale names: en-US de-DE fr-FR es-ES it pt-BR
# ru uk el ja ko zh-Hans zh-Hant. Pictures land in <output>/<locale>/01.png
# to 08.png (and 04b.png, the translator, which the set does not use).
# The floor plan in the documents chat is drawn by floor_plan.py.
set -u
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-27.1.app/Contents/Developer}
SIM="$1"; KIND="$2"; OUT="$3"; APP="$4"; shift 4
HERE=${0:A:h}
BUNDLE=com.aigoodbye.AIGoodbye
DINNER=D0000000-0000-4000-8000-000000000020
MOVE=D0000000-0000-4000-8000-000000000021
WAIT=${WAIT:-8}
mkdir -p "$OUT"
[ -f "$OUT/plan.jpg" ] || python3 "$HERE/floor_plan.py" "$OUT/plan.jpg" > /dev/null

xcrun simctl boot "$SIM" 2>/dev/null
xcrun simctl bootstatus "$SIM" -b > /dev/null 2>&1
xcrun simctl status_bar "$SIM" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl ui "$SIM" appearance light 2>/dev/null

for LOCALE in "$@"; do
  # The app's language code, and the region the dates and numbers follow.
  case "$LOCALE" in
    en-US) LANGUAGE=en; REGION=en_US ;;
    de-DE) LANGUAGE=de; REGION=de_DE ;;
    fr-FR) LANGUAGE=fr; REGION=fr_FR ;;
    es-ES) LANGUAGE=es; REGION=es_ES ;;
    it) LANGUAGE=it; REGION=it_IT ;;
    pt-BR) LANGUAGE=pt-BR; REGION=pt_BR ;;
    ru) LANGUAGE=ru; REGION=ru_RU ;;
    uk) LANGUAGE=uk; REGION=uk_UA ;;
    el) LANGUAGE=el; REGION=el_GR ;;
    ja) LANGUAGE=ja; REGION=ja_JP ;;
    ko) LANGUAGE=ko; REGION=ko_KR ;;
    zh-Hans) LANGUAGE=zh-Hans; REGION=zh_CN ;;
    # The store's one Traditional Chinese page is shown in Taiwan, Hong Kong
    # and Macau: its pictures show the interface in standard written
    # Chinese (zh-Hant, 4.0.1), not the written Cantonese of zh-HK.
    zh-Hant) LANGUAGE=zh-Hant; REGION=zh_TW ;;
    *) echo "unknown locale $LOCALE"; continue ;;
  esac
  # Apple Intelligence does not speak Russian, Ukrainian or Greek, and
  # the model list says so: a chat answered by it in one of them would
  # contradict the app's own screen. There the device is taken to have no
  # Apple Intelligence and Qwen3.5 Vision 2B answers, lent to the
  # Simulator from the Mac's disk so that it counts as downloaded:
  # SMALL_MODELS names a folder with mlx-community/Qwen3.5-2B-4bit in it
  # (the files themselves or hard links, not a link to the folder).
  EXTRA=(); MODEL=()
  case "$LOCALE" in
    ru|uk|el)
      EXTRA=(SIMCTL_CHILD_AIG_FORCE_NO_AI=1 SIMCTL_CHILD_AIG_MODELS_DIR="${SMALL_MODELS:?name the folder of the lent model}")
      MODEL=(-selectedModelId qwen3.5-2b) ;;
  esac
  DEST="$OUT/$LOCALE"; mkdir -p "$DEST"
  echo "SHOOTING $LOCALE" > "$OUT/status-$KIND"
  xcrun simctl terminate "$SIM" "$BUNDLE" > /dev/null 2>&1
  xcrun simctl uninstall "$SIM" "$BUNDLE" > /dev/null 2>&1
  xcrun simctl install "$SIM" "$APP"
  for service in microphone speech-recognition camera photos; do
    xcrun simctl privacy "$SIM" grant "$service" "$BUNDLE" 2>/dev/null
  done

  # shot <name> <seconds> <chat> <ENV=value ...>
  shot() {
    local name="$1" wait="$2" chat="$3"; shift 3
    local -a environment
    environment=(SIMCTL_CHILD_AIG_DEMO=1 SIMCTL_CHILD_AIG_DEMO_LANG="$LANGUAGE" SIMCTL_CHILD_AIG_DEMO_TOP=1
                 SIMCTL_CHILD_AIG_DEMO_PICTURE="$OUT/plan.jpg")
    environment+=("${EXTRA[@]}")
    for pair in "$@"; do environment+=("SIMCTL_CHILD_$pair"); done
    local -a arguments
    arguments=(-AppleLanguages "($LANGUAGE)" -AppleLocale "$REGION" -hasAcceptedTerms YES -hasSeenSetup YES
               -lastConversationId "$chat")
    arguments+=("${MODEL[@]}")
    [ "$KIND" = ipad ] && arguments+=(-showSidebar YES)
    xcrun simctl terminate "$SIM" "$BUNDLE" > /dev/null 2>&1
    env "${environment[@]}" xcrun simctl launch "$SIM" "$BUNDLE" "${arguments[@]}" > /dev/null 2>&1
    sleep "$wait"
    xcrun simctl io "$SIM" screenshot "$DEST/$name.png" > /dev/null 2>&1
  }

  # wanted <name>: every scene, or the ones ONLY names ("ONLY=08" or
  # "ONLY=01 06") when a single screen is taken again.
  wanted() { [ -z "${ONLY:-}" ] || [[ " $ONLY " == *" $1 "* ]]; }

  # The first launch writes the sample content; its picture is taken again.
  # The sheets come up over the chat, not over the open drawer: behind a
  # sheet the drawer and the dimmed chat beside it read as a glitch.
  shot 01 $((WAIT + 4)) $DINNER
  wanted 01 && shot 01 $WAIT $DINNER
  wanted 02 && shot 02 $((WAIT + 2)) $DINNER AIG_MENU_OPEN=project
  wanted 03 && shot 03 $((WAIT + 2)) $DINNER AIG_MENU_OPEN=settings AIG_SETTINGS_SCREEN=memory
  wanted 04 && shot 04 $WAIT $DINNER AIG_DEMO_OPEN=voice AIG_DEMO_VOICE=1
  wanted 04b && shot 04b $WAIT $DINNER AIG_ROUTE=translate
  wanted 05 && shot 05 $WAIT $DINNER AIG_DEMO_OPEN=recording
  wanted 06 && shot 06 $WAIT $MOVE
  wanted 07 && shot 07 $WAIT $DINNER AIG_DEMO_OPEN=models AIG_DEMO_MAC=1 AIG_MEMORY_LIMIT_GB=${MEMORY_GB:-6.3}
  # With the paired Mac of picture 07, so the Privacy Center says the
  # same about the user's own devices as the model list shows.
  wanted 08 && shot 08 $((WAIT + 2)) $DINNER AIG_MENU_OPEN=settings AIG_SETTINGS_SCREEN=privacy AIG_DEMO_MAC=1
  echo "$LOCALE $(ls "$DEST" | wc -l | tr -d ' ')" >> "$OUT/done-$KIND.txt"
done
xcrun simctl terminate "$SIM" "$BUNDLE" > /dev/null 2>&1
echo DONE > "$OUT/status-$KIND"
