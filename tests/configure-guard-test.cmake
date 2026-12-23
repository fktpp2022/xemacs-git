# Driver for the configure-widget-dialog-guard CTest (which now probes every
# unsupported-option guard):
#   cmake -DSRC=<source dir> -DSCRATCH=<scratch dir> -P configure-guard-test.cmake
#
# The default configure runs to completion in the scratch directory and its
# summary is checked.  The guard runs reuse that configured directory and only
# change one option, so they fail quickly without repeating detection.

if(NOT DEFINED SRC OR NOT DEFINED SCRATCH)
  message(FATAL_ERROR "Usage: cmake -DSRC=<source dir> -DSCRATCH=<scratch dir> -P configure-guard-test.cmake")
endif()

file(REMOVE_RECURSE "${SCRATCH}")

set(failures "")

function(run_configure name)
  execute_process(
    COMMAND ${CMAKE_COMMAND} -S "${SRC}" -B "${SCRATCH}" ${ARGN}
    RESULT_VARIABLE result
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error)
  set("${name}_result" "${result}" PARENT_SCOPE)
  set("${name}_output" "${output}\n${error}" PARENT_SCOPE)
endfunction()

run_configure(default)
if(NOT default_result EQUAL 0)
  string(APPEND failures "Default configure failed (exit ${default_result}):\n${default_output}\n")
endif()
if(NOT default_output MATCHES "Widgets: disabled \\(unsupported in CMake build\\)")
  string(APPEND failures "Default configure summary does not report widgets as unsupported:\n${default_output}\n")
endif()
if(NOT default_output MATCHES "Dialogs: disabled \\(unsupported in CMake build\\)")
  string(APPEND failures "Default configure summary does not report dialogs as unsupported:\n${default_output}\n")
endif()

# Every unsupported-option guard must fail configure, name its option, and
# explain the CMake limitation. Each probe forces all other guarded options
# OFF first — the scratch cache persists across runs, and the wrong guard
# would otherwise fire first and produce the wrong message.
set(guard_options
  XEMACS_WITH_DIALOGS XEMACS_WITH_WIDGETS XEMACS_WITH_GTK
  XEMACS_WITH_MSW XEMACS_WITH_LDAP XEMACS_WITH_POSTGRESQL
  XEMACS_WITH_DUMP_IN_EXEC)
foreach(opt IN LISTS guard_options)
  set(flags "")
  foreach(other IN LISTS guard_options)
    if(other STREQUAL opt)
      list(APPEND flags "-D${other}=ON")
    else()
      list(APPEND flags "-D${other}=OFF")
    endif()
  endforeach()
  string(TOLOWER "${opt}" probe)
  run_configure("${probe}" ${flags})
  if(${probe}_result EQUAL 0)
    string(APPEND failures "Configure accepted ${opt}=ON:\n${${probe}_output}\n")
  endif()
  if(NOT ${probe}_output MATCHES "${opt}")
    string(APPEND failures "Guard message does not name ${opt}:\n${${probe}_output}\n")
  endif()
  if(NOT ${probe}_output MATCHES "supported by the CMake")
    string(APPEND failures "Guard message does not explain the CMake limitation:\n${${probe}_output}\n")
  endif()
endforeach()

file(REMOVE_RECURSE "${SCRATCH}")

if(failures)
  message(FATAL_ERROR "${failures}")
endif()
