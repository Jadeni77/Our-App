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
# gone with the next build. Xcode calls /private/tmp just /tmp.
errors_in() {
  grep -E "error:" "$1" | sed "s|\(/private\)\{0,1\}${SOURCE#/private}/||g" | sort -u | head -20
}
