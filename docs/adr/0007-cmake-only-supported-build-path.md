# CMake is the only supported build path

The fork has carried two build systems since the CMake migration: the CMake tree that
every release of this fork actually builds, and the inherited autotools tree
(`configure`, `configure.ac`, per-directory `Makefile.in.in` files, module
`configure.ac` trees, `src/depend`, `build-msw-release.sh`) that nothing in the tree
exercises. We decided: **delete the autotools tree outright**; CMake becomes the one
*supported* build path (decision
[#219](https://github.com/fktpp2022/xemacs-git/issues/219), executed as sweep
[#227](https://github.com/fktpp2022/xemacs-git/issues/227)).

What was deleted: the root autotools files (`configure`, `configure.ac`, `aclocal.m4`,
`config.guess`, `config.sub`, `install-sh`, `Makefile.in.in`, `version.sh.in`,
`build-msw-release.sh`), the per-directory templates they fed (`src/`, `lwlib/`,
`lib-src/`, `man/`, module `Makefile.in.in`s), `src/depend` with its generator
`src/make-src-depend`, the module `configure.ac` trees (`canna/`, `ldap/`,
`postgresql/`, `sample/{external,internal}/`) with `modules/common/`
(`Makefile.common`, `configure-pre.ac`, `configure-post.ac`), `lisp/config.values.el`
(its consumer moved to CMake-recorded configuration per
[#228](https://github.com/fktpp2022/xemacs-git/issues/228)), and the VCS-era
`.cvsignore`/`.hgignore` files. `.gitignore` gains `aclocal.m4`, `autom4te.cache/`,
`config.cache`, `configure~` so autotools droppings cannot be re-added. Historical
records — ChangeLogs, ADRs, `README.unicode-internal` — stay untouched.

## Considered options

- **Delete** (chosen): the autotools tree has no consumer in or out of this tree — no
  CI, no script, no doc builds it; the one live consumer (`build-msw-release.sh`) drove
  the unmaintained `nt/` nmake build and a netinstall tool removed in 2010. CMake is
  provably self-contained: it references none of the deleted files, and the sweep's
  configure+build gate passed with them gone.
- **Mothball** (keep tracked, stop regenerating): rejected — a mothballed reference
  nobody regenerates is drift. The tracked `configure` was already one commit behind
  `configure.ac` and its default run printed the pre-purge lie "The old-Mule format
  will be used internally for text" (a stale `--with-unicode-internal` advertisement),
  with autoconf absent from the maintainer's machine. A build path that silently rots
  while looking buildable is worse than none.
- **Keep-alive** (maintain both): rejected — it doubles the maintenance surface of
  every structural change (the old-Mule purge, the switch removals) for a tree no
  consumer builds.

## Consequences

- **Upstream divergence is now visible in the tree**: upstream XEmacs 21.5.x still
  ships `configure` and the autotools tree; this fork no longer does. Future upstream
  imports that touch autotools files will not apply cleanly and must be taken by hand
  into the CMake build.
- **One *supported* build path** is the precise claim — not "one build path". The
  unmaintained `nt/` MSW sources (and their nmake makefiles) stay in the tree as
  historical/unmaintained files; making `nt/` actually build is out of scope for the
  hygiene map [#218](https://github.com/fktpp2022/xemacs-git/issues/218).
- The **MSW/Cygwin release-kit capability** `build-msw-release.sh` provided (win32
  tarball, Cygwin tarball, netinstall `setup.exe`) is retired in implementation and
  **re-homed to CMake/CPack, not dropped**: the tree already configures CPack
  generators for these platforms, and the rebuild is charted as its own effort,
  [Map: Release packaging from CMake/CPack — Windows and Cygwin](https://github.com/fktpp2022/xemacs-git/issues/229).
