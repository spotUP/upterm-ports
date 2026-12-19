#!/bin/sh
# install_all.sh UPKG: host check of `upkg install --all` and `upkg upgrade --all` (patch 0041).
# Install All asks the install questions of every package that has some ONCE, before any install, then installs
# unattended: the answers given are written into each package's questions file (the default field), so the
# unchanged postinst, which runs upkg-ask (a copy is in upkg-ask.fixture) without a terminal, takes them as its answers.
# The question pass here runs a counting stub ($UPKG_ASK_CMD) that answers "ANSWERED" to every question.
# On a pty the stub must find a terminal on descriptor 0: upkg-ask asks nothing without one (patch 0066).
# Asserts: the stub ran once per interactive package and before any postinst; the postinst of the interactive
# package recorded ANSWERED (not the packaged default); a plain package installed; --all with names is refused;
# a second `install --all` has nothing to do; `upgrade --all` upgrades like `upgrade` and keeps the earlier answers.
#   sh pkgs/opkg/check/install_all.sh build/host/opkg/inst/bin/upkg
set -eu
upkg=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
here=$(cd "$(dirname "$0")" && pwd)
w=$(mktemp -d "${TMPDIR:-/tmp}/install.XXXXXX")
trap '[ -n "${KEEP:-}" ] || rm -rf "$w"' EXIT
mkdir "$w/feed1" "$w/feed2" "$w/bin"
cp "$here/upkg-ask.fixture" "$w/bin/upkg-ask"
chmod +x "$w/bin/upkg-ask"
python3 -I - "$w" "$here" <<'PY'
import sys
w = sys.argv[1]; sys.path.insert(0, sys.argv[2])
from ipk import ipk, stanza, write_index
QUESTIONS = b'# the questions\nflavour|string|Which flavour?|vanilla|\nsure|yesno|Are you sure?|no|\n'
def build(feed, name, ver, interactive, upg=False):
    ctl = b'Package: %s\nVersion: %s\nArchitecture: m68k-amigaos\nMaintainer: t\nDescription: %s check\n' % (name.encode(), ver.encode(), name.encode())
    if interactive:
        ctl += b'UP-Term-Interactive: yes\n'
    files = [('./share/%s/f' % name, b'x\n', 0o644)]
    ctl_files = [('./control', ctl, 0o644)]
    if interactive:
        stage = './T/upkg-stage/%s-%s/Files/' % (name, ver)
        files.append((stage + 'questions', QUESTIONS, 0o644))
        # real shape of the generated postinst: ask over the staged questions, source the answers
        post = ('#!/bin/sh\nq=%s/T/upkg-stage/%s-%s/Files/questions\n'
                '"$ASKBIN/upkg-ask" "$q" "$q.answers" %s-%s && . "$q.answers"\n'
                'echo "$flavour/$sure" >> "$ROOT/answers-%s"\n'
                'IFS= read -r line || line=EOF; echo "$line" >> "$ROOT/stdin-%s"\n') % ('$ROOT', name, ver, name, ver, name, name)
        ctl_files.append(('./postinst', post.encode(), 0o755))
    pkg = ipk(ctl_files, files)
    fn = '%s_%s_m68k-amigaos.ipk' % (name, ver)
    open('%s/%s/%s' % (w, feed, fn), 'wb').write(pkg)
    return stanza(ctl, fn, pkg) + b'\n'
def feed(dirn, ver):
    write_index('%s/%s/Packages.gz' % (w, dirn),
                build(dirn, 'plain', ver, False) + build(dirn, 'asky', ver, True) + build(dirn, 'asky2', ver, True))
feed('feed1', '1.0')
feed('feed2', '2.0')
PY
# the question pass: a counting stub; its answers are what the postinst must record
cat > "$w/bin/ask" <<STUB
#!/bin/sh
# ask QUESTIONS ANSWERS NAME: count the call, check no package was installed yet, answer every question
echo "\$3" >> "$w/asked"
if [ -t 0 ]; then echo tty; else echo none; fi >> "$w/stdin-ask"
[ ! -e "$w/root/answers-asky" ] || echo "asked after an install" >> "$w/late"
printf "flavour='ANSWERED'\nsure='yes'\n" > "\$2"
# like the real upkg-ask, record the questions answered, so a later upgrade does not ask them again
[ -z "\$UPKG_ASK_STATE" ] || cp "\$2" "\$UPKG_ASK_STATE"
STUB
chmod +x "$w/bin/ask"
conf() {
  { echo "arch m68k-amigaos 10"; echo "src/gz test file://$w/$1"; echo "dest root $w/root"
    for o in lists_dir lock_file info_dir status_file cache_dir; do echo "option $o $w/$o"; done; } > "$w/conf"
}
mkdir "$w/root"
export ROOT="$w/root" ASKBIN="$w/bin"
conf feed1
"$upkg" -f "$w/conf" update >/dev/null 2>&1

"$upkg" -f "$w/conf" install --all plain >"$w/out" 2>&1 && { echo "[FAIL] install --all with a name was accepted"; exit 1; }
grep -q "takes no package names" "$w/out" || { echo "[FAIL] install --all plain: wrong refusal: $(cat "$w/out")"; exit 1; }

UPKG_ASK_CMD="$w/bin/ask" "$upkg" -f "$w/conf" install --all >"$w/out" 2>&1 || { echo "[FAIL] install --all: rc=$? $(tail -n 8 "$w/out")"; exit 1; }
inst=$("$upkg" -f "$w/conf" list-installed 2>&1 | sort | tr '\n' ' ')
[ "$inst" = "asky - 1.0 asky2 - 1.0 plain - 1.0 " ] || { echo "[FAIL] installed after install --all: $inst"; exit 1; }
[ "$(sort "$w/asked" | tr '\n' ' ')" = "asky-1.0 asky2-1.0 " ] || { echo "[FAIL] question pass ran for: $(cat "$w/asked" 2>/dev/null)"; exit 1; }
[ ! -e "$w/late" ] || { echo "[FAIL] a question was asked after an install had started"; exit 1; }
for n in asky asky2; do
  [ "$(cat "$w/root/answers-$n")" = "ANSWERED/yes" ] || { echo "[FAIL] $n postinst recorded '$(cat "$w/root/answers-$n" 2>/dev/null)', not the answers given up front"; exit 1; }
done
rm -f "$w/asked"
UPKG_ASK_CMD="$w/bin/ask" "$upkg" -f "$w/conf" install --all >"$w/out" 2>&1 || { echo "[FAIL] second install --all: $(cat "$w/out")"; exit 1; }
grep -q "Every add-on in the feeds is installed" "$w/out" || { echo "[FAIL] second install --all: $(cat "$w/out")"; exit 1; }
[ ! -e "$w/asked" ] || { echo "[FAIL] second install --all asked questions"; exit 1; }

conf feed2
"$upkg" -f "$w/conf" update >/dev/null 2>&1
echo TYPED | "$upkg" -f "$w/conf" upgrade --all >"$w/out" 2>&1 || { echo "[FAIL] upgrade --all: rc=$? $(tail -n 8 "$w/out")"; exit 1; }
inst=$("$upkg" -f "$w/conf" list-installed 2>&1 | sort | tr '\n' ' ')
[ "$inst" = "asky - 2.0 asky2 - 2.0 plain - 2.0 " ] || { echo "[FAIL] installed after upgrade --all: $inst"; exit 1; }
# Update All keeps the answers: the postinst of an upgraded package still records the answers of the install
# (a question the old version asked is not asked again; upgrade_new_questions.sh covers a question that is new)
for n in asky asky2; do
  [ "$(tail -n 1 "$w/root/answers-$n")" = "ANSWERED/yes" ] || { echo "[FAIL] $n postinst on upgrade --all recorded '$(tail -n 1 "$w/root/answers-$n")', not the earlier answers"; exit 1; }
done

# the question pass on a terminal, in a fresh root: the stub's descriptor 0 is that terminal
rm -rf "$w/root" "$w/info_dir" "$w/status_file" "$w/asked" "$w/stdin-ask"
mkdir "$w/root"
UPKG_ASK_CMD="$w/bin/ask" python3 -I - "$upkg" -f "$w/conf" install --all >"$w/out" 2>&1 <<'PY' || { echo "[FAIL] install --all on a pty: $(tail -n 8 "$w/out")"; exit 1; }
import os, pty, select, sys, time
# pty.fork, not pty.spawn: see list_messages.sh
pid, fd = pty.fork()
if pid == 0:
    os.execv(sys.argv[1], sys.argv[1:])
end = time.time() + 60; st = None
while st is None:
    if select.select([fd], [], [], 0.3)[0]:
        try: os.write(1, os.read(fd, 4096))
        except OSError: st = os.waitpid(pid, 0)[1]; break
    p, s = os.waitpid(pid, os.WNOHANG)
    if p: st = s
    elif time.time() > end: os.kill(pid, 9); sys.exit('no end after 60 s')
sys.exit(1 if st else 0)
PY
[ "$(tr '\n' ' ' < "$w/stdin-ask")" = "tty tty " ] || { echo "[FAIL] install --all on a pty: descriptor 0 of the question pass is: $(tr '\n' ' ' < "$w/stdin-ask")"; exit 1; }
echo "[OK] install --all asks each interactive package once up front, installs unattended with those answers; upgrade --all upgrades all; the question pass has the terminal on descriptor 0"
