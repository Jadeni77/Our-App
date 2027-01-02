# Read by the scripts that build the app, not run.
#
# The app is built from a copy outside the repo. A repo under ~/Desktop is usually in
# iCloud, and there Xcode opens the app's project only when iCloud lets it: while that is
# busy, it waits for as long as it takes and says nothing. What is built stays outside as
# well, because macOS tags files in iCloud with metadata that code signing refuses.

# copy_game: the game as it is now, to a folder in $BUILD. SOURCE says which. Every checkout
# of the repo has one of its own: two that shared it would build each other's code.
copy_game() {
  mkdir -p "$BUILD" && BUILD="$(cd "$BUILD" && pwd)" || return
  SOURCE="$BUILD/source-$(pwd | cksum | cut -d ' ' -f 1)"
  mkdir -p "$SOURCE" && rsync -a --delete Farshore Packages "$SOURCE/"
}

# errors_in <log>: what went wrong, with the paths of the repo. A repair made in the copy is
# gone with the next build. Xcode calls /private/tmp just /tmp. One test keeps the storage
# from its file, and what CoreData has to say about that is no error.
errors_in() {
  grep -E "error:" "$1" | grep -v "CoreData" | sed "s|\(/private\)\{0,1\}${SOURCE#/private}/||g" | sort -u | head -20
}

# failed_in <log>: the tests that failed, each with what it has to say about that. On a machine
# that is thrown away after the run there is no other place to read it.
failed_in() {
  awk '/✘ Test [a-z]/ { print; said = 1; next } said && /↳/ { print; next } { said = 0 } /Test run with/' "$1" | cut -c 1-900 | head -60
}

# why_it_stopped <log>: what the system wrote down when the test program stopped in the middle of that log, and where it was just then. A
# machine that is thrown away after the run cannot be asked later. When there is too little memory the system stops it without a word.
why_it_stopped() {
  local report
  report="$(find ~/Library/Logs/DiagnosticReports -name 'xctest*.ips' -newer "$(dirname "$1")" 2>/dev/null | sort | tail -1)"
  if [ -z "$report" ]; then
    echo "There is no report of it in ~/Library/Logs/DiagnosticReports. The last there was to read before that:"
    sed '/^Restarting after/q' "$1" | tail -12 | cut -c 1-200
    return
  fi
  python3 - "$report" <<'END'
import json, sys
with open(sys.argv[1]) as file: report = json.loads(file.read().split("\n", 1)[1])
images = [image.get("name", "?") for image in report["usedImages"]]
def show(frames):
    for frame in frames[:30]:
        place = f'{frame["sourceFile"]}:{frame.get("sourceLine")}' if "sourceFile" in frame else ""
        print("  ", images[frame["imageIndex"]], str(frame.get("symbol", "?"))[:140], place)
print(report.get("exception", {}).get("type"), report.get("exception", {}).get("subtype", ""), report.get("termination", {}).get("indicator", ""))
for said in report.get("asi", {}).values(): print(*said, sep="\n")
if "lastExceptionBacktrace" in report: show(report["lastExceptionBacktrace"])
thread = report["threads"][report["faultingThread"]]
print("On", thread.get("queue") or thread.get("name") or "a thread without a name")
show(thread["frames"])
END
}
