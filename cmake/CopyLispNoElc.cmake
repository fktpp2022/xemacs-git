# CopyLispNoElc.cmake
#
# Copy lisp/ into the build tree, EXCLUDING *.elc.
#
# Why exclude: a .elc left in the source tree by an in-source build may
# predate the current compiler (e.g. a fix in bytecomp.el) yet carries a
# .elc-version header that update-elc accepts.  copy_directory re-stamps
# it with the current time, so update-elc sees a .elc newer than its .el
# and skips recompiling it -- silently shipping stale bytecode from a
# "clean" build (the #166 recurrence).  The build tree must compile its
# own .elc from .el, never inherit one.
#
# Also wipe the build tree's own .elc when bytecomp.el changes: the
# compiler change can carry a format-version bump (spec #208 moved the
# ";ELC" version byte to 22), after which the reader refuses every .elc
# the previous compiler wrote -- update-elc would die at its first
# `load' instead of recompiling.  Removing them all lets the tree
# recompile from source at the current format.
#
# Invoked at BUILD time from src/CMakeLists.txt with:
#   cmake -DSRC_LISP_DIR=<src>/lisp -DBUILD_DIR=<bin> -P copy-lisp-no-elc.cmake
file(COPY "${SRC_LISP_DIR}" DESTINATION "${BUILD_DIR}"
     PATTERN "*.elc" EXCLUDE)

if("${SRC_LISP_DIR}/bytecomp.el" IS_NEWER_THAN "${BUILD_DIR}/lisp/bytecomp.elc")
  file(GLOB_RECURSE stale_elc
       "${BUILD_DIR}/lisp/*.elc"
       "${BUILD_DIR}/modules/*.elc")
  if(stale_elc)
    file(REMOVE ${stale_elc})
    list(LENGTH stale_elc stale_elc_count)
    message(STATUS "bytecomp.el is newer than its .elc: wiped "
                   "${stale_elc_count} build-tree .elc for recompilation "
                   "at the current bytecode format")
  endif()
endif()
