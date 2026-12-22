# Driver for the configure-widget-dialog-guard CTest:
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

run_configure(widgets -DXEMACS_WITH_WIDGETS=ON)
if(widgets_result EQUAL 0)
  string(APPEND failures "Configure accepted XEMACS_WITH_WIDGETS=ON:\n${widgets_output}\n")
endif()
if(NOT widgets_output MATCHES "XEMACS_WITH_WIDGETS")
  string(APPEND failures "Widget guard message does not name XEMACS_WITH_WIDGETS:\n${widgets_output}\n")
endif()
if(NOT widgets_output MATCHES "not supported by the CMake")
  string(APPEND failures "Widget guard message does not explain the CMake limitation:\n${widgets_output}\n")
endif()

run_configure(dialogs -DXEMACS_WITH_DIALOGS=ON -DXEMACS_WITH_WIDGETS=OFF)
if(dialogs_result EQUAL 0)
  string(APPEND failures "Configure accepted XEMACS_WITH_DIALOGS=ON:\n${dialogs_output}\n")
endif()
if(NOT dialogs_output MATCHES "XEMACS_WITH_DIALOGS")
  string(APPEND failures "Dialog guard message does not name XEMACS_WITH_DIALOGS:\n${dialogs_output}\n")
endif()
if(NOT dialogs_output MATCHES "not supported by the CMake")
  string(APPEND failures "Dialog guard message does not explain the CMake limitation:\n${dialogs_output}\n")
endif()

# The unsupported-option guards from the option-surface audit (#246): each
# must also fail configure, name its option, and explain the limitation.
# Every probe forces all other guarded options OFF first — the scratch cache
# persists across runs, and the wrong guard would otherwise fire first and
# produce the wrong message.
set(guarded_options
  XEMACS_WITH_DIALOGS XEMACS_WITH_WIDGETS XEMACS_WITH_GTK
  XEMACS_WITH_MSW XEMACS_WITH_LDAP XEMACS_WITH_POSTGRESQL
  XEMACS_WITH_DUMP_IN_EXEC)
set(new_guards XEMACS_WITH_GTK XEMACS_WITH_MSW XEMACS_WITH_LDAP
  XEMACS_WITH_POSTGRESQL XEMACS_WITH_DUMP_IN_EXEC)
foreach(opt IN LISTS new_guards)
  if(opt STREQUAL "XEMACS_WITH_DUMP_IN_EXEC" AND WIN32)
    # The DUMP_IN_EXEC guard only fires on non-Windows hosts.
    continue()
  endif()
  set(flags "")
  foreach(other IN LISTS guarded_options)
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
