#!/bin/sh
# postinst_fail.sh UPKG: host check that one failed postinst does not spoil later installs.
# Stock opkg 0.9.0 leaves such a package "unpacked" and configures it again on every later install.
# An add-on's postinst deletes its staged files, so it failed each time and the other install
# returned non-zero although it succeeded. The postinst here does the same: it needs the packaged
# file, deletes it, and fails while $w/broken exists.
#   sh pkgs/opkg/check/postinst_fail.sh build/host/opkg/inst/bin/upkg
set -eu
upkg=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
here=$(cd "$(dirname "$0")" && pwd)
w=$(mktemp -d "${TMPDIR:-/tmp}/postinstfail.XXXXXX")
trap 'rm -rf "$w"' EXIT
mkdir "$w/feed"
feed() {	# feed VERSION: the feed offers pfail, pok and pdep (depends on pfail) at VERSION
python3 -I - "$w" "$here" "$1" <<'PY'
import sys
w = sys.argv[1]; sys.path.insert(0, sys.argv[2])
from ipk import ipk, stanza, write_index
index = b''
for name in ('pfail', 'pok', 'pdep'):
    ctl = 'Package: %s\nVersion: %s\nArchitecture: m68k-amigaos\nMaintainer: t\nDescription: postinst check\n' % (name, sys.argv[3])
    if name == 'pdep':
        ctl += 'Depends: pfail\n'
    ctl = ctl.encode()
    post = '#!/bin/sh\necho run >> %s/%s.runs\n' % (w, name)
    if name == 'pfail':
        post += '[ -f %s/root/pfail.stage ] || { echo "stage gone" >&2; exit 10; }\nrm %s/root/pfail.stage\n[ ! -f %s/broken ] || exit 14\n' % (w, w, w)
    pkg = ipk([('./control', ctl, 0o644), ('./postinst', post.encode(), 0o755)],
              [('./%s.stage' % name, b'stage\n', 0o644)])
    fn = '%s_%s_m68k-amigaos.ipk' % (name, sys.argv[3])
    open('%s/feed/%s' % (w, fn), 'wb').write(pkg)
    index += stanza(ctl, fn, pkg) + b'\n'
write_index('%s/feed/Packages.gz' % w, index)
PY
"$upkg" -f "$w/conf" update >/dev/null 2>"$w/err" || die "update"
}
die() { echo "[FAIL] $1: $(cat "$w/err")"; exit 1; }
up() { "$upkg" -f "$w/conf" "$@" >"$w/out" 2>"$w/err"; }
runs() { wc -l < "$w/pfail.runs" | tr -d ' '; }
state() { sed -n "/^Package: $1\$/,/^\$/s/^Status: .* //p" "$st"; }
{ echo "arch m68k-amigaos 10"; echo "src/gz test file://$w/feed"; echo "dest root $w/root"
  for o in lists_dir lock_file info_dir status_file cache_dir; do echo "option $o $w/$o"; done; } > "$w/conf"
st="$w/root$w/status_file"   # a dest keeps its status file under its own root
feed 1.0
touch "$w/broken"
if up install pfail; then die "failing postinst reported success"; fi
[ "$(state pfail)" = half-installed ] || die "state after the failure is '$(state pfail)'"
up install pok || die "a later install of another package failed"
[ "$(state pok)" = installed ] || die "pok is '$(state pok)'"
[ "$(runs)" = 1 ] || die "the later install ran the failed postinst again"
if up install pfail; then die "failing retry reported success"; fi
[ "$(runs)" = 2 ] || die "retry did not run postinst"
grep -q 'stage gone' "$w/err" "$w/out" && die "retry did not unpack the files again"
[ "$(state pfail)" = half-installed ] || die "state after the failed retry is '$(state pfail)'"
up remove pfail || die "remove of the failed package"
[ -z "$(state pfail)" ] || [ "$(state pfail)" = not-installed ] || die "removed package is '$(state pfail)'"
if up install pfail; then die "failing install after remove reported success"; fi
rm "$w/broken"
up install pfail || die "retry after the cause is gone"
[ "$(state pfail)" = installed ] || die "state after the good retry is '$(state pfail)'"
up install pfail || die "install of an installed package"
[ "$(runs)" = 4 ] || die "an installed package was installed again"
# a failed package as a dependency is installed again first
up remove pfail || die "remove"
touch "$w/broken"; up install pfail && die "broken install reported success"; rm "$w/broken"
up install pdep || die "package that depends on a failed one"
[ "$(state pfail)$(state pdep)" = installedinstalled ] || die "dependency: '$(state pfail)', '$(state pdep)'"
# a newer version replaces a failed one through upgrade
up remove pdep || die "remove pdep"; up remove pfail || die "remove"
touch "$w/broken"; up install pfail && die "broken install reported success"; rm "$w/broken"
feed 2.0
up upgrade || die "upgrade over a failed package"
[ "$(state pfail)" = installed ] || die "state after upgrade is '$(state pfail)'"
[ "$(grep -c '^Package: pfail$' "$st")" = 1 ] || die "two pfail records after upgrade"
echo "[OK] opkg postinst: a failed package is half-installed, later installs succeed, install/upgrade/remove recover it"
