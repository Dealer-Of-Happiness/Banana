#!/bin/zsh
# Runs the design tour (AIGoodbyeUITests/AIGoodbyeDesignTour.swift) once and
# leaves the pictures in a folder, named <tag>-<screen>.png.
#
#   design-tour.sh <simulator-id> <tag> [options]
#
#   --out DIR          where the pictures go        (default /tmp/aig/design/before)
#   --dd DIR           derived data of a finished `xcodebuild build-for-testing`
#   --dark             dark appearance              (default light)
#   --lang CODE        app language, e.g. de, ja    (default en)
#   --size NAME        Dynamic Type size, e.g. UICTContentSizeCategoryAccessibilityXXXL
#   --fresh            uninstall the app first, so the first-run and empty-state
#                      tests see a new install
#   --only TEST        one test of the tour, e.g. test06Settings (repeatable)
#
# Build first:
#   xcodebuild build-for-testing -project AIGoodbye.xcodeproj -scheme AIGoodbye \
#     -destination "id=<simulator-id>" -derivedDataPath <dd>
#
# The usual set for a before/after comparison (test09Essentials is the
# thirty main screens; without --only every test runs, about 120 pictures):
#   design-tour.sh $SIM light --fresh
#   design-tour.sh $SIM dark  --dark --only test09Essentials
#   design-tour.sh $SIM axxxl --size UICTContentSizeCategoryAccessibilityXXXL --only test09Essentials
#   design-tour.sh $SIM de --lang de --only test09Essentials
#   design-tour.sh $SIM ja --lang ja --only test09Essentials
#   design-tour.sh $IPAD ipad --fresh --only test01FirstRun --only test09Essentials --only test08Landscape
set -u
SIM="$1"; TAG="$2"; shift 2
OUT=/tmp/aig/design/before
DD="$HOME/Developer/aig-wt/dd/wt6"
APPEARANCE=light; LANGUAGE=en; SIZE=""; FRESH=0
ONLY=()
while [ $# -gt 0 ]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --dd) DD="$2"; shift 2 ;;
    --dark) APPEARANCE=dark; shift ;;
    --lang) LANGUAGE="$2"; shift 2 ;;
    --size) SIZE="$2"; shift 2 ;;
    --fresh) FRESH=1; shift ;;
    --only) ONLY+=("-only-testing:AIGoodbyeUITests/AIGoodbyeDesignTour/$2"); shift 2 ;;
    *) echo "unknown option $1"; exit 2 ;;
  esac
done
[ ${#ONLY[@]} -eq 0 ] && ONLY=("-only-testing:AIGoodbyeUITests/AIGoodbyeDesignTour")

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-27.1.app/Contents/Developer}"
PROJECT_DIR="$(cd "$(dirname "$0")/../../AIGoodbye" && pwd)"
BUNDLE=com.aigoodbye.AIGoodbye
mkdir -p "$OUT"

xcrun simctl boot "$SIM" 2>/dev/null
xcrun simctl bootstatus "$SIM" -b > /dev/null 2>&1
# A calm status bar, the same in every picture.
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 2>/dev/null
# The tour sets the appearance itself as well; set here it is certain.
xcrun simctl ui "$SIM" appearance "$APPEARANCE" 2>/dev/null
if [ "$FRESH" = 1 ]; then xcrun simctl uninstall "$SIM" "$BUNDLE" 2>/dev/null; fi
# The system's permission prompts are not the app's design.
for service in microphone speech-recognition camera photos; do
  xcrun simctl privacy "$SIM" grant "$service" "$BUNDLE" 2>/dev/null
done

cd "$PROJECT_DIR"
TEST_RUNNER_AIG_DESIGN_TOUR=1 \
TEST_RUNNER_AIG_TOUR_TAG="$TAG" \
TEST_RUNNER_AIG_TOUR_DIR="$OUT" \
TEST_RUNNER_AIG_TOUR_APPEARANCE="$APPEARANCE" \
TEST_RUNNER_AIG_TOUR_LANGUAGE="$LANGUAGE" \
TEST_RUNNER_AIG_TOUR_CONTENT_SIZE="$SIZE" \
xcodebuild test-without-building -project AIGoodbye.xcodeproj -scheme AIGoodbye \
  -destination "id=$SIM" -derivedDataPath "$DD" -parallel-testing-enabled NO "${ONLY[@]}"
STATUS=$?
xcrun simctl ui "$SIM" appearance light 2>/dev/null
xcrun simctl status_bar "$SIM" clear 2>/dev/null
echo "pictures: $(ls "$OUT" | grep -c "^$TAG-") in $OUT"
exit $STATUS
