# Driver for the menubar first-open gate:
#   cmake -DXEMACS=<binary> -DPROBE=<probe binary> -DHAVE_GTK=<1|0> -DSETUP=<setup.el> -P menubar-first-open-gate.cmake
#
# The empty-first-open bug is a GTK menubar layout race: the popup maps
# before XEmacs populates the menu, so the FIRST opening of a menubar item
# shows the 240x25 placeholder box.  (A second opening of the same item is
# populated, which is why every input path gets its own fresh XEmacs below.)
# The gate drives a live frame with XTest and measures the override-redirect
# popup windows: a height under 100 px is the placeholder (populated menus
# are 127-539 px tall), and a popup too far from the hovered/clicked item
# means the switch did not happen.
#
# Checks, each in a fresh XEmacs:
#   A. First click on every menubar item opens a populated menu.
#   B. Hover-switch to every menubar item (click File, move to item) opens
#      a populated menu.
#   C. F10 and Right-arrow open populated menus.
#
# Exits 0 with "N checks, M failures" when M is 0, 1 otherwise.
# SKIP: when there is no display, the probe was not built, or the build
# is not GTK (the bug and the fix are GTK-specific).

if(NOT DEFINED XEMACS OR NOT DEFINED PROBE OR NOT DEFINED HAVE_GTK OR NOT DEFINED SETUP)
  message(FATAL_ERROR
    "Usage: cmake -DXEMACS=<binary> -DPROBE=<probe> -DHAVE_GTK=<1|0> -DSETUP=<setup.el> -P menubar-first-open-gate.cmake")
endif()

if(NOT HAVE_GTK)
  message("SKIP: not a GTK build; the first-open gate needs the GTK menubar")
  return()
endif()

if(NOT EXISTS "${PROBE}")
  message("SKIP: probe binary not found at ${PROBE} (needs libXtst)")
  return()
endif()

set(have_display FALSE)
if(DEFINED ENV{DISPLAY} AND NOT "$ENV{DISPLAY}" STREQUAL "")
  set(have_display TRUE)
elseif(DEFINED ENV{WAYLAND_DISPLAY} AND NOT "$ENV{WAYLAND_DISPLAY}" STREQUAL "")
  set(have_display TRUE)
endif()
if(NOT have_display)
  message("SKIP: no display reachable; set DISPLAY to run the menubar first-open gate")
  return()
endif()

message("INFO: driving ${XEMACS} with ${PROBE}")

find_program(BASH bash)
set(checks 0)
set(failures 0)
set(xemacs_pid "")
set(frame_w 0)
set(frame_x 0)
set(frame_y 0)
set(centers "")

# --- Session lifecycle -------------------------------------------------------

# Start a fresh XEmacs, wait for its frame, pin it, and scan the menubar
# items into `centers` (frame-relative x of each item's ink cluster).
function(start_xemacs)
  set(xe_log "${CMAKE_CURRENT_BINARY_DIR}/menubar-gate-xemacs.log")
  execute_process(
    COMMAND "${BASH}" -c "\"${XEMACS}\" -q -no-site-file -l '${SETUP}' > '${xe_log}' 2>&1 & echo $!"
    OUTPUT_VARIABLE pid
    OUTPUT_STRIP_TRAILING_WHITESPACE)
  set(xemacs_pid "${pid}" PARENT_SCOPE)
  message("INFO: XEmacs pid ${pid}")

  execute_process(
    COMMAND "${PROBE}" frame 60
    OUTPUT_VARIABLE fout
    OUTPUT_STRIP_TRAILING_WHITESPACE)
  if(fout STREQUAL "" OR fout MATCHES "^none$")
    message("FAIL: no XEmacs frame found")
    set(xemacs_pid "" PARENT_SCOPE)
    return()
  endif()

  execute_process(COMMAND "${PROBE}" pin 120 80 OUTPUT_QUIET)
  execute_process(COMMAND sleep 1)
  execute_process(
    COMMAND "${PROBE}" frame
    OUTPUT_VARIABLE fout
    OUTPUT_STRIP_TRAILING_WHITESPACE)
  if(NOT fout MATCHES "id=0x[0-9a-f]+ ([0-9]+)x([0-9]+)\\+([0-9]+)\\+([0-9]+)")
    message("FAIL: could not read frame geometry: ${fout}")
    set(xemacs_pid "" PARENT_SCOPE)
    return()
  endif()
  set(fw "${CMAKE_MATCH_1}")
  set(fx "${CMAKE_MATCH_3}")
  set(fy "${CMAKE_MATCH_4}")
  set(frame_w "${fw}" PARENT_SCOPE)
  set(frame_x "${fx}" PARENT_SCOPE)
  set(frame_y "${fy}" PARENT_SCOPE)
  message("INFO: frame ${fw}x? at ${fx},${fy}")

  # CSD layout at the default 80x30 frame: menubar text band y 59..76; the
  # clusters at x 0..31 and at the right edge are the frame's shadows.
  execute_process(
    COMMAND "${PROBE}" items 59 76
    OUTPUT_VARIABLE items_out
    OUTPUT_STRIP_TRAILING_WHITESPACE)
  math(EXPR edge_r "${fw} - 40")
  set(found "")
  string(REPLACE "\n" ";" lines "${items_out}")
  foreach(line ${lines})
    if(line MATCHES "center=([0-9]+)")
      set(c "${CMAKE_MATCH_1}")
      if(c GREATER_EQUAL 40 AND c LESS edge_r)
        list(APPEND found "${c}")
      endif()
    endif()
  endforeach()
  set(centers "${found}" PARENT_SCOPE)
  list(LENGTH found n)
  message("INFO: ${n} menubar items: ${found}")
endfunction()

function(stop_xemacs)
  if(NOT xemacs_pid STREQUAL "")
    execute_process(COMMAND "${BASH}" -c "kill ${xemacs_pid} 2>/dev/null")
    execute_process(COMMAND sleep 0.5)
  endif()
  set(xemacs_pid "" PARENT_SCOPE)
endfunction()

# Record one check: a popup must exist, be at least 100 px tall, and (when
# EXPECT_CENTER >= 0) sit under the menubar item at that frame-relative x.
function(check_populated label expect_center)
  math(EXPR checks_n "${checks} + 1")
  set(checks ${checks_n} PARENT_SCOPE)
  execute_process(COMMAND sleep 0.7)
  execute_process(
    COMMAND "${PROBE}" popups
    OUTPUT_VARIABLE popups_out
    OUTPUT_STRIP_TRAILING_WHITESPACE
    RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0 OR popups_out STREQUAL "")
    # No popup at all can be a slow/missed input event (WSLg first motion),
    # so re-query once.  An EMPTY popup is never retried: that is the bug.
    execute_process(COMMAND sleep 1)
    execute_process(
      COMMAND "${PROBE}" popups
      OUTPUT_VARIABLE popups_out
      OUTPUT_STRIP_TRAILING_WHITESPACE
      RESULT_VARIABLE rc)
  endif()
  if(NOT rc EQUAL 0 OR popups_out STREQUAL "")
    message("FAIL: ${label}: no popup appeared")
    math(EXPR f "${failures} + 1")
    set(failures ${f} PARENT_SCOPE)
    return()
  endif()
  string(REGEX MATCH "([0-9]+)x([0-9]+)\\+([0-9]+)\\+([0-9]+)" _ "${popups_out}")
  set(h "${CMAKE_MATCH_2}")
  set(px "${CMAKE_MATCH_3}")
  if(h LESS 100)
    message("FAIL: ${label}: EMPTY popup (${CMAKE_MATCH_0}); expected populated")
    math(EXPR f "${failures} + 1")
    set(failures ${f} PARENT_SCOPE)
    return()
  endif()
  if(expect_center GREATER_EQUAL 0)
    math(EXPR rel_x "${px} - ${frame_x}")
    math(EXPR lo "${expect_center} - 55")
    math(EXPR hi "${expect_center} + 25")
    if(rel_x LESS lo OR rel_x GREATER hi)
      message("FAIL: ${label}: popup at frame x=${rel_x}, expected near ${expect_center} (${CMAKE_MATCH_0})")
      math(EXPR f "${failures} + 1")
      set(failures ${f} PARENT_SCOPE)
      return()
    endif()
  endif()
  message("ok: ${label}: ${CMAKE_MATCH_0}")
endfunction()

function(press_escape)
  execute_process(COMMAND "${PROBE}" key Escape OUTPUT_QUIET RESULT_VARIABLE rc)
  execute_process(COMMAND sleep 0.6)
  execute_process(
    COMMAND "${PROBE}" popups
    OUTPUT_VARIABLE popups_out
    OUTPUT_STRIP_TRAILING_WHITESPACE)
  if(NOT popups_out STREQUAL "")
    execute_process(COMMAND "${PROBE}" key Escape OUTPUT_QUIET)
    execute_process(COMMAND sleep 0.6)
  endif()
endfunction()

# Warm-up motion: WSLg drops a fake press that follows the very first
# fake motion of a session, so move the pointer somewhere harmless first.
function(warm_up)
  math(EXPR wx "${frame_x} + 40")
  math(EXPR wy "${frame_y} + 300")
  execute_process(COMMAND "${PROBE}" move ${wx} ${wy} OUTPUT_QUIET)
  execute_process(COMMAND sleep 0.5)
endfunction()

set(menubar_y_offset 68)  # frame-relative y inside the menubar band

# --- A. First click on every item -------------------------------------------
start_xemacs()
if(NOT centers STREQUAL "")
  warm_up()
  list(GET centers 0 file_center)
  foreach(c ${centers})
    math(EXPR click_x "${frame_x} + ${c}")
    math(EXPR click_y "${frame_y} + ${menubar_y_offset}")
    execute_process(COMMAND "${PROBE}" click ${click_x} ${click_y} OUTPUT_QUIET)
    check_populated("click@${c}" ${c})
    press_escape()
  endforeach()
endif()
stop_xemacs()

# --- B. Hover-switch to every item (fresh XEmacs: first openings) -----------
start_xemacs()
if(NOT centers STREQUAL "")
  warm_up()
  list(GET centers 0 file_center)
  math(EXPR file_x "${frame_x} + ${file_center}")
  math(EXPR click_y "${frame_y} + ${menubar_y_offset}")
  math(EXPR above_y "${frame_y} + 40")
  foreach(c ${centers})
    if(c STREQUAL file_center)
      continue()
    endif()
    math(EXPR hov_x "${frame_x} + ${c}")
    # Open File by clicking it, then enter the target item vertically from the
    # title bar so no other menubar item is crossed on the way.
    execute_process(COMMAND "${PROBE}" click ${file_x} ${click_y} OUTPUT_QUIET)
    execute_process(COMMAND sleep 0.7)
    execute_process(COMMAND "${PROBE}" move ${hov_x} ${above_y} OUTPUT_QUIET)
    execute_process(COMMAND sleep 0.25)
    execute_process(COMMAND "${PROBE}" move ${hov_x} ${click_y} OUTPUT_QUIET)
    check_populated("hover@${c}" ${c})
    press_escape()
  endforeach()
endif()
stop_xemacs()

# --- C. Keyboard: F10 and Right (fresh XEmacs) -------------------------------
start_xemacs()
if(NOT centers STREQUAL "")
  list(GET centers 0 file_center)
  # No explicit XSetInputFocus: it moves focus to the shell window and the
  # F10 key then never reaches the menubar.  A fresh instance already has
  # focus, so the keys land as they are.
  execute_process(COMMAND "${PROBE}" key F10 OUTPUT_QUIET)
  check_populated("F10" ${file_center})
  execute_process(COMMAND "${PROBE}" key Right OUTPUT_QUIET)
  check_populated("F10+Right" -1)
  press_escape()
endif()
stop_xemacs()

# --- Done --------------------------------------------------------------------
if(checks EQUAL 0)
  message("FAIL: no menubar items could be checked")
  math(EXPR failures "${failures} + 1")
endif()
message("${checks} checks, ${failures} failures")
if(failures GREATER 0)
  message(SEND_ERROR "${failures} of ${checks} menubar checks failed")
endif()
