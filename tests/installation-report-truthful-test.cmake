# Driver for the installation-report-truthful CTest:
#   cmake -DArtifact=<path> -P installation-report-truthful-test.cmake
#
# Mechanical gate for the generated Installation.txt report: it must be a
# flat, single-valued list.  Leftover autoconf conditional tokens (the old
# @if/@else/@endif blocks configure_file never evaluated) or a label
# carrying both "yes" and "no" fail the test.

if(NOT DEFINED Artifact)
  message(FATAL_ERROR
    "Usage: cmake -DArtifact=<path> -P installation-report-truthful-test.cmake")
endif()
if(NOT EXISTS "${Artifact}")
  message(FATAL_ERROR "Artifact ${Artifact} not found")
endif()

file(READ "${Artifact}" content)

set(all_failures "")
set(nfail 0)

# 1. No autoconf conditional tokens survive in the output.
string(REGEX MATCHALL "@(if|else|endif)[()]*@" leftover "${content}")
if(leftover)
  string(REGEX REPLACE ";" ", " leftover "${leftover}")
  message(STATUS "FAIL leftover conditional token: ${leftover}")
  string(APPEND all_failures "Leftover conditional token: ${leftover}\n")
  math(EXPR nfail "${nfail} + 1")
else()
  message(STATUS "PASS no leftover conditional tokens")
endif()

# 2. No label may carry both answers.  Labels are the text before the colon
# on report lines; every entry is one "  <label>: yes|no" line.
set(contradictions "")
string(REGEX MATCHALL "\n  [^\n:]+: (yes|no)" lines "${content}")
foreach(line IN LISTS lines)
  string(REGEX REPLACE "\n  *([^\n:]+): (yes|no)" "\\1" label "${line}")
  if(DEFINED seen_${label})
    if(NOT seen_${label} STREQUAL "${line}")
      list(APPEND contradictions "${label}")
    endif()
  endif()
  set(seen_${label} "${line}")
endforeach()
list(REMOVE_DUPLICATES contradictions)
if(contradictions)
  string(REPLACE ";" ", " contradictions "${contradictions}")
  message(STATUS "FAIL contradictory labels: ${contradictions}")
  string(APPEND all_failures "Contradictory labels: ${contradictions}\n")
  math(EXPR nfail "${nfail} + 1")
else()
  message(STATUS "PASS every label carries exactly one answer")
endif()

if(all_failures)
  string(STRIP "${all_failures}" all_failures)
  message(STATUS "TOTAL: 1 checks, ${nfail} failures")
  message(FATAL_ERROR "${all_failures}")
else()
  message(STATUS "TOTAL: 1 checks, 0 failures")
endif()
