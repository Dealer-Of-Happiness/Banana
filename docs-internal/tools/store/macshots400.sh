#!/bin/zsh
# The Mac windows behind the 4.0 Mac App Store screenshots, in every
# language: real pictures of the window of the isolated trial copy
# (ci_scripts/mac-trial.sh; never a build with the real identifier), taken
# with `screencapture -l`, so the title bar, a sheet and its shadow are the
# system's own. The screen must be unlocked and the terminal allowed to
# record it; with RENDER=1 the app draws its window itself (see below and
# mac_render.py), for a Mac whose screen is locked. The copy runs under an identifier and a folder of its own
# (…mactrial.shots, /tmp/aig-mac-trial-shots), so a trial copy somebody
# else has open is left alone.
#
#   macshots400.sh <derived data>/Build/Products <output folder> <locale ...>
#
# Before each language the copy's stored data is removed, so the sample
# content (DemoContent) is written again in that language. Pictures land
# in <output>/<locale>/01.png to 07.png, 2432 x 1520 pixels (a sheet
# reaches a little below its window: 2432 x 1544).
#   01 chat   02 documents   03 project   04 memory   05 models
#   06 devices   07 chat, dark
set -u
HERE=${0:A:h}
REPO=${HERE:h:h:h}
PRODUCTS="$1"; OUT="$2"; shift 2
export TRIAL=${TRIAL:-/tmp/aig-mac-trial-shots}
export AIG_TRIAL_IDENTIFIER=${AIG_TRIAL_IDENTIFIER:-com.aigoodbye.AIGoodbye.mactrial.shots}
export MODELS=${MODELS:-$HOME/Developer/models}
TOOL="$REPO/AIGoodbye/ci_scripts/mac-trial.sh"
CONTAINER="$HOME/Library/Containers/$AIG_TRIAL_IDENTIFIER/Data/Library/Application Support"
DINNER=D0000000-0000-4000-8000-000000000020
MOVE=D0000000-0000-4000-8000-000000000021
SIZE=${SIZE:-1216x708}
mkdir -p "$OUT" "$TRIAL"
[ -x "$TRIAL/mac_windows" ] || swiftc -O "$HERE/mac_windows.swift" -o "$TRIAL/mac_windows" || exit 1
zsh "$TOOL" make "$PRODUCTS" > "$OUT/make.log" 2>&1 || { echo "no trial copy, see $OUT/make.log"; exit 1; }
python3 "$HERE/floor_plan.py" "$TRIAL/out/plan.jpg" > /dev/null

# The display stays awake for the length of the run: a screen that locks
# itself half way gives no more window pictures.
caffeinate -d -i -u -w $$ &

# With RENDER=1 (a locked screen) the app draws itself instead: the window
# and a sheet as two pictures and the title bar's words in a text file,
# which mac_render.py puts together the way the Mac shows them.
RENDER=${RENDER:-0}

# capture <file>: the copy's main window (the widest one of its process).
capture() {
  local pid id
  if [ "$RENDER" = 1 ]; then
    local name=${1:t:r} folder=${1:h}/render
    mkdir -p "$folder"
    rm -f "$TRIAL/out/$name-window.png" "$TRIAL/out/$name-sheet.png" "$TRIAL/out/$name.txt"
    zsh "$TOOL" do "parts $name" "dump $name"
    mv -f "$TRIAL/out/$name-window.png" "$TRIAL/out/$name.txt" "$folder/" 2>/dev/null
    [ -f "$TRIAL/out/$name-sheet.png" ] && mv -f "$TRIAL/out/$name-sheet.png" "$folder/"
    return 0
  fi
  pid=$(pgrep -f "$TRIAL/Debug-maccatalyst/AIGoodbye.app" | head -1)
  id=$("$TRIAL/mac_windows" | awk -v p="$pid" '$2 == p && $5 > w { w = $5; id = $1 } END { print id }')
  [ -n "$id" ] || { echo "no window for $1"; return 1; }
  screencapture -x -o -l "$id" "$1"
}

for LOCALE in "$@"; do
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
  DEST="$OUT/$LOCALE"; mkdir -p "$DEST"
  echo "SHOOTING $LOCALE" > "$OUT/status-mac"
  zsh "$TOOL" quit
  # Only ever the trial copy's own container: the identifier is checked
  # by mac-trial.sh, and the path is spelled out here once more.
  case "$CONTAINER" in
    */Containers/com.aigoodbye.AIGoodbye.mactrial*/Data/Library/Application\ Support) rm -rf "$CONTAINER" ;;
    *) echo "refusing to clear $CONTAINER"; exit 1 ;;
  esac
  ENVIRONMENT=(AIG_MODELS_DIR=$MODELS AIG_DEMO=1 AIG_DEMO_TOP=1 AIG_DEMO_LANG=$LANGUAGE
               AIG_DEMO_PICTURE=/private$TRIAL/out/plan.jpg AIG_SETTINGS_SCREEN=memory)
  # Apple Intelligence does not speak Russian, Ukrainian or Greek, and
  # the model list says so: there one of the lent models answers (the
  # small one; selecting a model does not load it).
  PICK=()
  case "$LOCALE" in ru|uk|el) PICK=("model ${MODEL:-qwen3.5-2b}" "sleep 1") ;; esac
  ARGUMENTS="-macWindowSize $SIZE -AppleLanguages ($LANGUAGE) -AppleLocale $REGION"

  # First launch: the sample content is written. Second: the project's
  # sheet over the project's chat (it can only be asked for at launch).
  TRIAL_ARGS="$ARGUMENTS -lastConversationId $DINNER" zsh "$TOOL" run "${ENVIRONMENT[@]}"
  sleep 10
  zsh "$TOOL" quit
  TRIAL_ARGS="$ARGUMENTS -lastConversationId $MOVE" zsh "$TOOL" run "${ENVIRONMENT[@]}" AIG_MENU_OPEN=project
  sleep 9
  zsh "$TOOL" do "${PICK[@]}" "appear light" "sleep 2"
  capture "$DEST/03.png"
  zsh "$TOOL" do "dismiss" "sleep 1" "chat 0" "sleep 2"
  capture "$DEST/01.png"
  zsh "$TOOL" do "chat 1" "sleep 2"
  capture "$DEST/02.png"
  zsh "$TOOL" do "settings" "sleep 4"
  capture "$DEST/04.png"
  zsh "$TOOL" do "dismiss" "sleep 1" "menu chooseModel" "sleep 3"
  capture "$DEST/05.png"
  zsh "$TOOL" do "dismiss" "sleep 1" "menu devices" "sleep 3"
  capture "$DEST/06.png"
  zsh "$TOOL" do "dismiss" "sleep 1" "appear dark" "chat 2" "sleep 3"
  capture "$DEST/07.png"
  zsh "$TOOL" do "appear light"
  echo "$LOCALE $(ls "$DEST" | wc -l | tr -d ' ')" >> "$OUT/done-mac.txt"
done
zsh "$TOOL" quit
echo DONE > "$OUT/status-mac"
