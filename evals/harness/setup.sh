#!/bin/zsh
# Builds the Mac harness with the scenario jobs (EvalScenarios.swift, EvalChat.swift): the
# harness folder's own sources, the app sources its setup.sh copies, and the
# ones the scenarios add (ChatContextStore, DocumentIndex with DocumentFacts,
# TurnDocuments), and UnknownSubject, which PeopleGuard asks. In a folder of its own, so that it does not disturb a
# harness someone else has built in /tmp/harness.
#
# Usage: setup.sh <harness folder> [repo root] [Debug|Release]
#   export AIG_HARNESS=/tmp/harness-scenarios/ddr/Build/Products/Release/harness
set -e
HERE="${0:A:h}"
BASE="${1:?the harness folder (with Package.swift, main.swift, EvalServer.swift)}"
REPO="${2:-${HERE:h:h}}"
CONFIG="${3:-Release}"
ROOT="${AIG_SCENARIO_ROOT:-/tmp/harness-scenarios}"
APP="$REPO/AIGoodbye/AIGoodbye"
DST="$ROOT/Sources/harness"
rm -rf "$DST"
mkdir -p "$DST"
cp "$BASE/Package.swift" "$ROOT/Package.swift"
cp "$BASE/main.swift" "$BASE/AppStubs.swift" "$BASE/EvalServer.swift" "$BASE/EvalAppMode.swift" "$DST/"
cp "$HERE/EvalScenarios.swift" "$HERE/EvalChat.swift" "$HERE/ScenarioStubs.swift" "$DST/"
# The app mode as this branch needs it (the word list, the question about a
# made-up name on every tier), in place of the harness folder's.
cp "$HERE/EvalAppMode.swift" "$DST/EvalAppMode.swift"
for f in TurnContext PeopleGuard UnknownSubject UnknownSubjectPhrases PromptBuilder PromptBuilderTemplates PromptBuilderTurn MemoryStore MemoryText MemorySelection MemoryRules ChatRecall \
         ChatContextStore DocumentIndex DocumentFacts DocumentFactsEntries TurnDocuments; do
  cp "$APP/Services/$f.swift" "$DST/"
done
cp "$APP/Models/AppLanguage.swift" "$DST/"
python3 - "$APP/Services/MLXIntegration.swift" "$DST/MLXIntegration.swift" "$APP/Services/MLXService.swift" "$DST/MLXServiceExtract.swift" "$DST/EvalServer.swift" <<'PY'
import sys
# As in the harness folder's setup.sh: MLXIntegration without the downloader,
# and three functions cut out of MLXService.
text = open(sys.argv[1]).read()
start = text.index("/// Downloads through the app's own")
end = text.index("/// What every chat template")
open(sys.argv[2], "w").write(text[:start] + text[end:])
service = open(sys.argv[3]).read()
def function(name):
    begin = service.index("    nonisolated static func " + name + "(")
    depth, index, seen = 0, begin, False
    while True:
        ch = service[index]
        if ch == "{": depth += 1; seen = True
        elif ch == "}":
            depth -= 1
            if seen and depth == 0: break
        index += 1
    return service[begin:index + 1]
body = "\n\n".join(function(n) for n in ("trimHistory", "shortened", "weightedLength"))
open(sys.argv[4], "w").write("// Cut out of the app's MLXService.swift by setup.sh. Do not edit.\nimport Foundation\n\nenum MLXService {\n" + body + "\n}\n")
# The server hands a job with "scenario" to EvalScenarios.swift.
server = open(sys.argv[5]).read()
mark = '        if job["app"] as? Bool == true {'
assert mark in server, "EvalServer.swift has changed: the scenario jobs are not wired in"
server = server.replace(mark, '''        if job["scenario"] is String {
            emit(await answerScenarioJob(job, container: container, model: model))
            MLX.Memory.clearCache()
            continue
        }
''' + mark, 1)
open(sys.argv[5], "w").write(server)
PY
cd "$ROOT"
if [ "$CONFIG" = "Release" ]; then DD="$ROOT/ddr"; else DD="$ROOT/dd"; fi
# The packages the harness in /tmp/harness has already fetched and built are
# reused when they are there: nothing is downloaded again.
if [ ! -d "$DD" ] && [ -d "/tmp/harness/${DD:t}" ]; then
  cp -Rc "/tmp/harness/${DD:t}" "$DD"
  [ -f /tmp/harness/Package.resolved ] && cp /tmp/harness/Package.resolved "$ROOT/Package.resolved"
fi
DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer xcodebuild -scheme harness -destination 'platform=macOS' \
  -configuration "$CONFIG" -derivedDataPath "$DD" -skipMacroValidation -skipPackagePluginValidation \
  -disableAutomaticPackageResolution -skipPackageUpdates build > "$ROOT/build-$CONFIG.log" 2>&1 \
  && echo BUILD_OK || { echo BUILD_FAILED; grep -E "error:" "$ROOT/build-$CONFIG.log" | sort -u | head -30; exit 1; }
ls -la "$DD/Build/Products/$CONFIG/harness"
