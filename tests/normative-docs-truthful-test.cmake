# Driver for the normative-docs-truthful CTest:
#   cmake -DSRC=<source dir> -P normative-docs-truthful-test.cmake
#
# Mechanical gate for the post-migration tree: normative documentation
# must describe the UTF-8-internal/CMake reality, not the purged options
# or old-Mule representation (#222, spec'd in #226).  Runs fixture-free:
# it only inspects `git ls-files` from the source directory and needs no
# build.  Prints PASS/FAIL per token check plus a total; exits nonzero
# naming every offending file:line.

if(NOT DEFINED SRC)
  message(FATAL_ERROR "Usage: cmake -DSRC=<source dir> -P normative-docs-truthful-test.cmake")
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

# Include set: the normative docs a reader would act on.  Historical
# records (ChangeLogs, docs/adr, docs/research, CHANGES-beta) stay out
# and keep their tokens.
set(included_files "")
foreach(path IN LISTS tracked)
  if(path MATCHES "^man/.*\\.texi$" OR
     path STREQUAL "INSTALL" OR
     path STREQUAL "CLAUDE.md" OR
     path STREQUAL "GLOSSARY.md" OR
     path MATCHES "^docs/user-config/")
    list(APPEND included_files "${path}")
  endif()
endforeach()

# Removed-feature tokens: zero occurrences in the include set.  Bare
# `jit-charset` deliberately absent: man/xemacs/custom.texi legitimately
# names the cnfonts-jit-charset tag.
set(tokens
    "--with-unicode-internal"
    "XEMACS_WITH_UNICODE_INTERNAL"
    "--with-mule"
    "XEMACS_WITH_MULE"
    "chinese-big5-1"
    "chinese-big5-2"
)

set(all_failures "")
set(nfail 0)

foreach(token IN LISTS tokens)
  string(LENGTH "${token}" token_len)
  set(token_failures "")
  set(token_failed FALSE)
  foreach(path IN LISTS included_files)
    if(NOT EXISTS "${SRC}/${path}")
      continue()
    endif()
    file(READ "${SRC}/${path}" content)
    # Literal search, no line splitting: split-based numbering drifts on
    # ';' and blank lines.  Count newlines before each hit instead.
    set(rest "${content}")
    set(base 0)
    # Loop style note: no while(TRUE) -- under unset CMP0012 the bare
    # constant is not a boolean and the body never runs (silent vacuous
    # pass).  A variable + EQUAL condition sidesteps the policy entirely.
    string(FIND "${rest}" "${token}" pos)
    while(NOT pos EQUAL -1)
      string(SUBSTRING "${rest}" 0 ${pos} prefix)
      string(REGEX MATCHALL "\n" nl "${prefix}")
      list(LENGTH nl nl_count)
      math(EXPR line_no "${base} + ${nl_count} + 1")
      string(APPEND token_failures "  ${path}:${line_no}\n")
      set(token_failed TRUE)
      math(EXPR skip "${pos} + ${token_len}")
      math(EXPR base "${base} + ${pos} + ${token_len}")
      string(SUBSTRING "${rest}" ${skip} -1 rest)
      string(FIND "${rest}" "${token}" pos)
    endwhile()
  endforeach()

  if(token_failed)
    message(STATUS "FAIL ${token}")
    string(APPEND all_failures "${token}:\n${token_failures}\n")
    math(EXPR nfail "${nfail} + 1")
  else()
    message(STATUS "PASS ${token}")
  endif()
endforeach()

# Verdict ---------------------------------------------------------------------
list(LENGTH tokens tokens_count)
if(all_failures)
  string(STRIP "${all_failures}" all_failures)
  message(STATUS "TOTAL: ${tokens_count} checks, ${nfail} failures")
  message(FATAL_ERROR "${all_failures}")
else()
  message(STATUS "TOTAL: ${tokens_count} checks, 0 failures")
endif()
