#!/bin/sh
# answer.sh UPKG-UI: host check that upkg-ui writes what the user chose to stderr. The cases of
# "tty" only record the host's output for the Amiga to match, so they cannot see a wrong answer:
# from 2026-10-27 to 2026-12-19 ui_stop cleared the widget state first, and every text answer was
# empty, every menu gave its first row and every button an empty label.
set -eu
bin=$(cd "$(dirname "$1")" && pwd)
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
w=$(mktemp -d "${TMPDIR:-/tmp}/answer.XXXXXX")
trap 'rm -rf "$w"' EXIT
"$root/tools/run-tty.sh" "$bin" "$here" "$w" > /dev/null
bad=0
want() {
	got=$(cat "$w/$1.file")
	if [ "$got" = "$2" ]; then echo "[OK] answer: $1: $got"
	else echo "[FAIL] answer: $1: \"$got\", want \"$2\""; bad=1; fi
}
want input "H!"
want menu c
want hotkey "r b"
want hotenter "enter a"
want textbox Next
want texthot Next
exit $bad
