# Driver for the no-autotools-footprint CTest:
#   cmake -DSRC=<source dir> -P no-autotools-footprint-test.cmake
#
# Mechanical gate for the post-migration tree: one supported build path,
# CMake, with no tracked autotools artifacts or VCS-era leftovers (#227).
# Runs fixture-free: it only inspects `git ls-files` from the source
# directory and needs no build.  Prints PASS/FAIL per check plus a total;
# exits nonzero naming every offending path.

if(NOT DEFINED SRC)
  message(FATAL_ERROR "Usage: cmake -DSRC=<source dir> -P no-autotools-footprint-test.cmake")
endif()

execute_process(
  COMMAND git ls-files
  WORKING_DIRECTORY "${SRC}"
  RESULT_VARIABLE git_result
  OUTPUT_VARIABLE tracked
  ERROR_VARIABLE git_error
  OUTPUT_STRIP_TRAILING_WHITESPACE)
if(NOT git_result EQUAL 0)
  message(FATAL_ERROR "git ls-files failed in ${SRC}:\n${git_error}")
endif()

string(REPLACE "\n" ";" tracked "${tracked}")

set(failures "")
set(nfail 0)

# --- Check 1: explicit manifest --------------------------------------------
# Every path deleted by the autotools sweep must be absent from the
# tracked tree (#227).
set(manifest
    src/depend
    src/make-src-depend
    lisp/config.values.el
    build-msw-release.sh
    version.sh.in
    src/.dbxrc.in
    src/.gdbinit.in.in)

list(LENGTH manifest manifest_count)
set(manifest_ok TRUE)
foreach(path IN LISTS manifest)
  list(FIND tracked "${path}" idx)
  if(NOT idx EQUAL -1)
    set(manifest_ok FALSE)
    string(APPEND failures "manifest: ${path} is tracked\n")
  endif()
endforeach()

if(manifest_ok)
  message(STATUS "PASS manifest: none of the ${manifest_count} #227 paths is tracked")
else()
  math(EXPR nfail "${nfail} + 1")
  message(STATUS "FAIL manifest: #227 path(s) resurrected (named in verdict)")
endif()

# --- Check 2: basename rule --------------------------------------------------
# No tracked path may carry a basename owned by the autotools toolchain or
# a pre-git VCS.  cmake/*.in templates and nt/ do not collide after the
# sweep, so no exemption list is expected.
set(denylist
    configure
    configure.ac
    aclocal.m4
    config.guess
    config.sub
    install-sh
    Makefile.in
    Makefile.in.in
    config.h.in
    config.values.in
    .cvsignore
    .hgignore)

set(offenders "")
foreach(path IN LISTS tracked)
  get_filename_component(name "${path}" NAME)
  list(FIND denylist "${name}" idx)
  if(NOT idx EQUAL -1)
    string(APPEND offenders "  ${path}\n")
  endif()
endforeach()

if(offenders)
  string(APPEND failures "basename: tracked autotools/VCS-era path(s):\n${offenders}")
  math(EXPR nfail "${nfail} + 1")
  message(STATUS "FAIL basename: autotools/VCS-era path(s) are tracked")
else()
  message(STATUS "PASS basename: no tracked path carries a denied basename")
endif()

# --- Verdict -----------------------------------------------------------------
if(failures)
  string(STRIP "${failures}" failures)
  message(STATUS "TOTAL: 2 checks, ${nfail} failed")
  message(FATAL_ERROR "${failures}")
else()
  message(STATUS "TOTAL: 2 checks, 0 failures")
endif()
