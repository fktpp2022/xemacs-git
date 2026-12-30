# Driver for the configure-widget-dialog-guard CTest (which now probes every
# unsupported-option guard — widgets, dialogs, MSW, LDAP, PostgreSQL,
# DUMP_IN_EXEC — plus the flipped GTK probe from ticket 266, which asserts
# that XEMACS_WITH_GTK=ON configures successfully with X11 forced off):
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
# (GTK is not in this list since ticket 266: it configures successfully and
# is probed below, see gtk-on.)
set(guard_options
  XEMACS_WITH_DIALOGS XEMACS_WITH_WIDGETS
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
  # Keep the cache free of GTK and X11 state left over from probes below.
  list(APPEND flags -DXEMACS_WITH_GTK=OFF)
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

# Ticket 266 flips the GTK probe: configure with GTK=ON must succeed, force
# the X11 console off with a status message (mirroring the deleted autoconf
# --with-gtk path), and report GTK enabled.  Runs last so its GTK=ON cache
# entry cannot bleed into the guard probes above.
set(gtk_flags "")
foreach(other IN LISTS guard_options)
  list(APPEND gtk_flags "-D${other}=OFF")
endforeach()
list(APPEND gtk_flags -DXEMACS_WITH_GTK=ON -DXEMACS_WITH_X11=ON)
run_configure(gtk-on ${gtk_flags})
if(NOT "${gtk-on_result}" EQUAL 0)
  string(APPEND failures "Configure failed with XEMACS_WITH_GTK=ON (exit ${gtk-on_result}):\n${gtk-on_output}\n")
endif()
if(NOT "${gtk-on_output}" MATCHES "Configuring GTK, forcing XEMACS_WITH_X11 to OFF")
  string(APPEND failures "GTK configure does not report forcing X11 off:\n${gtk-on_output}\n")
endif()
if(NOT "${gtk-on_output}" MATCHES "GTK: enabled")
  string(APPEND failures "GTK configure summary does not report GTK as enabled:\n${gtk-on_output}\n")
endif()
if(NOT "${gtk-on_output}" MATCHES "X11: disabled")
  string(APPEND failures "GTK configure summary does not report the X11 console as disabled:\n${gtk-on_output}\n")
endif()

file(REMOVE_RECURSE "${SCRATCH}")

if(failures)
  message(FATAL_ERROR "${failures}")
endif()
