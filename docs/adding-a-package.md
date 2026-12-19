# Adding a package

This is how a Unix tool gets into the UP-Term package feed (`upkg install upkg-<name>`). You write a recipe and open a pull request. The owner reviews it, builds it, checks it on an Amiga and releases it. You do not need an Amiga or the m68k compiler.

## 1. Scope and trust

- The owner builds and releases every package. A merged recipe becomes a program, and often an install script, that runs on other people's Amigas. For that reason every recipe, patch and install script is read line by line before it is merged. Expect questions.
- A pull request adds or changes files under `pkgs/<name>/`. Nothing else is needed for a package that is only data and programs (the rows in the vtcon repository are generated, section 5).
- Licences are judged case by case. There is no fixed list of accepted licences. Say in the pull request what the licence is, where its text is (a URL or a file in the source), and what it says about redistribution of binaries and source. The owner decides each one.

## 2. Worked example: `pkgs/tree`

`pkgs/tree/recipe.mk` is the smallest real recipe (20 lines). A recipe is a make fragment: every variable starts with the package name and an underscore.

```make
tree_VERSION   := 2.2.1
tree_URL       := https://gitlab.com/OldManProgrammer/unix-tree/-/archive/$(tree_VERSION)/unix-tree-$(tree_VERSION).tar.gz
tree_ARCHIVE   := $(DL)/tree-$(tree_VERSION).tar.gz
tree_SHA256    := 70d9c6fc7c5f4cb1f7560b43e2785194594b9b8f6855ab53376f6bd88667ee04
tree_LICENSE   := GPL-2.0-or-later
tree_LICENSE_FILES := LICENSE
tree_DEPS      := ixcompat
tree_BINS      := bin/tree
tree_STACK     := 65536
```

| Line | Meaning |
|------|---------|
| `_VERSION`, `_URL` | The upstream release. Use a release archive over `https`, not a git branch. |
| `_ARCHIVE` | Where the download is kept (`$(DL)` is `build/dl`). |
| `_SHA256` | The hash of the archive. Compute it from the file you downloaded: `shasum -a 256 build/dl/<file>`. Never copy it from a web page. |
| `_LICENSE` | The licence as an SPDX name, shown in the kit's `SOURCES.txt`. |
| `_LICENSE_FILES` | The licence files inside the source tree. The build copies them into the kit's `licenses/<name>/`. Leave empty only if the file is `COPYING`. |
| `_DEPS` | Packages built first. `ixcompat` is the Unix compatibility library every program links. |
| `_BINS` | The installed programs, relative to the install prefix. These are checked after the build. |
| `_STACK` | The stack size in bytes the program asks for (a `$STACK:` cookie is linked in). Every program needs one. |

The build steps follow. `_CONFIGURE_CMD`, `_BUILD_CMD` and `_INSTALL_CMD` replace the default step (`./configure`, `make`, `make install`) when the package has no configure script. Tree has a plain Makefile:

```make
tree_CONFIGURE_CMD = rsync -a --exclude .git $(tree_SRC)/ $(tree_OBJ)/
tree_BUILD_CMD = $(MAKE) -C $(tree_OBJ) tree CC="$(ROOT)/tools/m68k-cc" LDFLAGS="-Wl,$(OBJ)/tree.stack.o" \
	CFLAGS="$(CPU) -O2 -I$(SYSINC)" OBJS="... $(SYSLIB)/libixcompat.a"
tree_INSTALL_CMD = install -d $(SYSROOT)$(PREFIX)/bin ... && install -m 755 $(tree_OBJ)/tree $(SYSROOT)$(PREFIX)/bin/tree ...
```

The `HOST_*` commands build the same source on your own computer. Their only purpose is to produce the expected output of the check cases (next paragraph). Upstream code written for Linux may need a portability flag to build on your computer: figlet calls `getopt` without including `unistd.h`, which macOS clang rejects, so its host build adds `CFLAGS="-O2 -include unistd.h"`. Put such flags in the `HOST_*` command; the Amiga build has its own flags:

```make
tree_HOST_CONFIGURE_CMD = rsync -a --exclude .git $(tree_SRC)/ $(tree_HOBJ)/
tree_HOST_BUILD_CMD = $(MAKE) -C $(tree_HOBJ) tree CFLAGS="-O2" LDFLAGS= && mkdir -p $(tree_HOBJ)/inst/bin && \
	cp $(tree_HOBJ)/tree $(tree_HOBJ)/inst/bin/tree
```

The check cases are `pkgs/tree/check/cases`: one `name<TAB>command` per line, run in a copy of `pkgs/tree/check/data`.

```
version	tree --version
basic	tree d
dirsonly	tree -d d
```

The host build runs each line and writes the output as the expected result. The owner later runs the same lines on an Amiga and compares. A good case set covers the options people use, plus one failing case (`tree nosuchdir`).

Run the example from a checkout of this repository. It needs `curl`, `rsync`, `make` and a C compiler.

```
$ make host-tree JOBS=2
...
fetched tree-2.2.1.tar.gz (sha256 ok)
...
20 expected outputs in <checkout>/build/expected/tree
```

Check your own recipe with the lint (it needs no build):

```
$ sh tools/recipe_lint.sh tree
recipe_lint: tree ok
```

Programs for the Amiga are built by the owner with `make <name>`; you cannot do that without the toolchain, and you do not have to.

## 3. Rules (from RULES.md)

1. One recipe per package: `pkgs/<name>/recipe.mk`. Changes to upstream source are patches in `pkgs/<name>/patches/`, made with `git format-patch`. After editing the unpacked source in `build/src/<name>`, `make <name>-patches` writes them.
2. No fork of the project. Everything links `libixcompat.a` from the separate `ixemul-vtcon` repository. If the program needs a C library function that is missing, the fix goes into `ixemul-vtcon` first, never into the recipe.
3. No `fork()`. A program that links `fork` fails the binary check. Patch it to `posix_spawn` or `vfork` plus `exec`.
4. Every program carries a stack cookie (`_STACK`). It also sets `__stack`, the size `ixemul.library` extends the stack to at the start, so the program gets its stack from a shell that ignores the cookie too.
5. Build with at most 4 jobs (`JOBS`, default 4).
6. Never name a CPU or FPU flag (`-m68020`, `-m68060`, `-m68881`) in a recipe. Pass `$(CPU)` for compiles and `$(SYSINC)` / `$(SYSLIB)` for headers and libraries, as the `tree` example does; CMake recipes get the same value as `UPTERM_CPU` from `mk/amiga-ixemul.cmake`. Every package is about to be built twice (section 5a), and these variables are what change between the two builds.

## 4. Pull request steps

1. `pkgs/<name>/recipe.mk` with the fields above.
2. `_SHA256` from the file you fetched. `make host-<name>` fetches it and stops with `want` and `got` if the hash is wrong.
3. Licence fields and the licence text or URL in the pull request (section 6).
4. `pkgs/<name>/check/cases` and `check/data`.
5. `make host-<name>` output: the last lines pasted into the pull request.
6. `sh tools/recipe_lint.sh <name>` is ok.
7. If it is a feed package, the generated rows (section 5).
8. No binaries, archives or build output in the pull request.

### What the checks do

The pull request workflow (`.github/workflows/pr.yml`) runs on GitHub, on the changed packages only, with no secrets:

- `recipe lint`: `tools/recipe_lint.sh`. Fails on empty required fields, a non-https URL, a program with no check cases.
- `sha256 of the download`: `tools/fetch.sh` downloads `_URL` and compares. A wrong hash fails and prints `want` and `got`:

  ```
  fetch.sh: sha256 mismatch for https://...: want 0000...0000, got 70d9...ee04 (kept as ....bad)
  ```
- `make test`: the repository's host tests.
- `host build (advisory)`: `make host-<name>`, only for recipes that define `HOST_*` commands. A failure is shown but does not block the merge, because the Linux build of the same source is a smoke test and not the Amiga build.
- `feed rows match vtcon`: for recipes that set `_FEED_ID`, `pkg_rows.py check` against the main branch of the UP-Term repository.

A green workflow is not a release. The owner still builds for the Amiga.

## 5. Making a recipe a feed package

A recipe without `_FEED_ID` is a program of the base kit (`tree` is one): it ships in the main archive and has no package of its own. To publish a separate package, add three optional fields:

```make
bitchx_FEED_ID   := upkg-bitchx
bitchx_SUMMARY   := BitchX IRC client in UP-Term:bin and its IRCLIB in UP-Term:lib/bx
bitchx_FEED_MIN_BASE := 1.0
```

`_FEED_ID` is the package name in the feed. `_SUMMARY` is its one-line description. `_FEED_MIN_BASE` is the lowest base version it works with (empty means the current one). `_DATA` lists extra directories the package installs (BitchX: `lib/bx`). Every path the install step puts under the prefix that is not a `_BINS` program must be named in `_DATA`, or the package leaves it out: figlet installs its fonts to `share/figlet`, so its recipe says

```make
figlet_DATA      := share/figlet
```

Without that line the generated rows hold `bin/figlet` only and the package installs a figlet that cannot find its font. `pkg_rows emit` and `pkg_rows check` read the install step (`_INSTALL_CMD`) and stop, naming the path, when something it installs is covered by neither `_BINS` nor `_DATA`. (Man pages under `share/man` are listed through the prose file instead; a recipe whose install step is the default `make install` names no path, so the tool cannot compare it: list every installed drawer in `_DATA` yourself.)

The rows that the vtcon repository needs (a line in `dist/packages.txt`, lines in `dist/slim.txt` and the six files of `dist/addons/<name>/`) are generated from the recipe. `$VTCON` is a checkout of https://github.com/spotUP/UP-Term. Run both commands from this repository:

```
$ python3 $VTCON/tools/pkg_rows.py emit bitchx --ports . --out /tmp/rows
pkg_rows: bitchx -> /tmp/rows
$ python3 $VTCON/tools/pkg_rows.py check bitchx --ports .
$
```

`emit` writes the rows into the directory you give (add `--write` to put them into the vtcon tables). `check` prints nothing and exits 0 when the committed rows equal the generated ones, and prints `[DRIFT]` lines naming the file and row otherwise. `bitchx` is the finished example: its row is `dist/packages.txt` line 30 and its files are in `dist/addons/bitchx/`. For a recipe with no `_FEED_ID` the tool says so and writes nothing:

```
$ python3 $VTCON/tools/pkg_rows.py emit tree --ports .
pkg_rows: tree has no _FEED_ID: a base-kit program, no feed rows
```

Text the recipe cannot say (the Installer wording, the README) comes from `tools/pkg_rows_prose/<name>.json` in the vtcon repository, or from the summary when there is none.

## 5a. Two builds: 68020 and FPU (being added)

The feed is getting two builds of every package (plan `thoughts/shared/plans/2026-10-27-ports-fpu-variants.md` in the UP-Term repository, ledger row PORTS-FPU-VARIANTS). Until that plan lands, only the 68020 build exists.

| build | compiler flags | opkg `Architecture` | runs on |
|---|---|---|---|
| 68020, soft float | `-m68020` | `m68k-amigaos` (priority 10) | every supported Amiga |
| FPU | `-m68060 -m68881 -D__NO_MATH_INLINES` | `m68k-amigaos-fpu` (priority 20) | a 68040 or 68060 with an FPU |

- Users do not choose. At startup upkg reads `SysBase->AttnFlags`; on a 68040 or 68060 with an FPU it registers `m68k-amigaos-fpu`, and opkg installs the higher-priority build. Every other machine gets the 68020 build. A 68030 with a 68882 gets the 68020 build: there is no third build.
- Both ipks carry the same `Package` name and version; only `Architecture` and the file name (`<id>_<version>_<arch>.ipk`) differ.
- `-D__NO_MATH_INLINES` is required: the compat `math.h` clashes with GCC's inline `atan2` under `-m68881`.
- The FPU build links against its own sysroot, so 68020 and FPU objects never mix.
- What this means for a recipe: follow rule 6 of section 3. A recipe that uses `$(CPU)`, `$(SYSINC)` and `$(SYSLIB)` needs no change; a recipe that names a CPU flag builds a 68020 binary into the FPU package.
- Which builds a port needs: the 68020 soft-float build is required for every port. An extra FPU build is only for maths-heavy ports. The feed marks it by the opkg `Architecture` field, `m68k-amigaos-fpu` (priority 20) against `m68k-amigaos` (priority 10); note in the pull request if you think a port needs it.
- Check both builds when the owner asks for it: the rig check in section 7 runs on a 68060 rig (FPU build) and on a 68020 rig (68020 build).

## 6. Licence checklist

- `_LICENSE` is set and `_LICENSE_FILES` names the licence texts in the source.
- The pull request says what the licence allows for redistribution of the compiled program and of the source.
- GPL and similar licences: the kit carries the source offer. `make kit-stage` copies the recipe, the patches and the downloaded source into `userland-src`, and writes the `SOURCES.txt` row (name, version, URL, sha256, licence). Check that your package appears there.
- The licence is judged case by case. If it restricts redistribution, say so; the owner may decline.

## 7. What the owner does

Owner steps, in order:

1. Read the diff, above all any install script and patch (they run on users' machines). Check the licence rows and the host of the URL.
2. Fetch the archive independently and compare the sha256.
3. `make <name>` (`JOBS=2` if the machine is busy), then `make host-<name>`.
4. In the vtcon repository: `python3 tools/pkg_rows.py emit <name> --ports <this checkout> --write` (when the package already has rows, because the recipe changed during review, add `--replace`: it rewrites that package's rows in place and leaves every other row byte-identical; without it the tool refuses), apply any hunk the generator cannot write yet, then run the tests of the touched files with `make test ONLY=<suite>` (for the rows themselves: `make test ONLY=pkg_rows`, with `UPTERM_PORTS=<this checkout>` until the ports branch is merged).
5. Merge the pull request first. A pull-request branch cannot build the feed: `make dist` needs the kit staged from this repository's `main` (`build/kit/userland/STAGED-FROM` must equal the `HEAD` of a clean checkout that is an ancestor of `origin/main`). So: check out `main` here, run `make kit-stage` (it builds every package and stamps `STAGED-FROM`), then in the vtcon repository run `make dist` with the vendor NDK unpacked at `vendor/ndk-3.2r4-Include_H` (a fresh worktree has none; `make dist` stops with "the NDK headers are missing" otherwise). Confirm `build/ipk/<id>_*.ipk` and the new stanza in `Packages`. There is no narrower target: `dist-index` depends on every `dist-*`.
6. Rig check: `python3 tools/rig/rig.py start --max --purpose "<session>: check <name> ipk"`, then `make wasabi`, `make amiga` and `python3 tools/rig/rig.py install`. Install the `build/ipk/<id>_*.ipk` from step 5 with `upkg`, run the `check` cases, uninstall, confirm the drawer is gone, then `python3 tools/rig/rig.py stop`. The rig check comes after the merge because the `.ipk` exists only then; a recipe that fails here gets a fix pull request before step 7, and nothing reaches users because the upload waits.
7. Commit the vtcon rows, bump the version and publish the release with `gh release create` as vtcon's RULES.md describes (the upload is the owner's step).
8. On a clean rig: `upkg update && upkg install <id>`.

## 8. Not accepted yet

- Your own feed or your own package server.
- Binary-only packages (the source and a reproducible build are required).
- Packages that need a change to the C library. Those go to `ixemul-vtcon` first, then here.
