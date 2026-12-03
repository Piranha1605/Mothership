#!/bin/zsh
# Crash watch: runs a command and fails when the app wrote a crash report while it ran.
# Usage: tools/crashcheck.sh <command...>       for example: tools/crashcheck.sh tools/selftest.sh
# Prints CRASH <file> for every new report and exits 1; otherwise exits with the command's own code.
# CRASH_DIR overrides the report folder (tests).
set -u
(( $# )) || { echo "usage: tools/crashcheck.sh <command...>" >&2; exit 2; }
dir=${CRASH_DIR:-$HOME/Library/Logs/DiagnosticReports}
marker=$(mktemp "${TMPDIR:-/tmp}/crashcheck.XXXXXX")
"$@"
code=$?
# The system writes a report a few seconds after the process died. After a crash
# (exit code above 128) wait for it up to 15 s; otherwise look once after 1 s.
crashed=0
tries=1; (( code > 128 )) && tries=15
for (( i = 0; i < tries && !crashed; i++ )); do
  sleep 1
  # Since Version 5 the app is called Mothership; old Tagwerk reports still count.
  for f in "$dir"/Mothership-*.ips(N) "$dir"/Mothership_*.crash(N) "$dir"/Tagwerk-*.ips(N) "$dir"/Tagwerk_*.crash(N); do
    [[ $f -nt $marker ]] && { echo "CRASH $f"; crashed=1; }
  done
done
(( code > 128 && !crashed )) && echo "CRASH exit code $code (no report found)"
(( code > 128 )) && crashed=1
rm -f "$marker"
(( crashed )) && exit 1
exit $code
