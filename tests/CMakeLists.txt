# CTest definitions for XEmacs automated test suite
#
# Usage:
#   ctest                        # run all tests
#   ctest -R lisp-tests          # run a specific test
#   ctest --output-on-failure    # show output on failure

set(XEMACS_TEST_COMMAND
  "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/${PROGNAME}"
  -batch -l test-harness -f batch-test-emacs
)

# CONFIGURE_DEPENDS re-runs the glob when a test file is added, so a new
# automated/*.el registers itself on the next build instead of staying
# invisible to ctest until someone remembers to reconfigure.
file(GLOB TEST_FILES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/automated/*.el")
if(NOT HAVE_MODULES OR NOT TARGET xemacs-modules)
  list(FILTER TEST_FILES EXCLUDE REGEX "/module-tests\\.el$")
endif()
list(SORT TEST_FILES)

foreach(test_file ${TEST_FILES})
  get_filename_component(test_name "${test_file}" NAME_WE)
  add_test(
    NAME "${test_name}"
    COMMAND ${XEMACS_TEST_COMMAND} "${test_file}"
    WORKING_DIRECTORY "${CMAKE_BINARY_DIR}"
  )
  set_tests_properties("${test_name}" PROPERTIES
    TIMEOUT 120
    FIXTURES_REQUIRED xemacs_build
    FAIL_REGULAR_EXPRESSION "FAIL:|aborted"
  )
endforeach()

# The live ELPA test is network-labeled and SKIPPED unless enabled: it
# exits with SKIP_RETURN_CODE when ELPA_LIVE is unset (the elisp early-
# exit path calls (kill-emacs 125)), so a default ctest reports it as
# skipped rather than passed.  When enabled it does several live HTTPS
# fetches per harness pass, so give it a generous network-sized timeout
# instead of the default 120 s.
set_tests_properties(elpa-live-tests PROPERTIES
  LABELS "network"
  TIMEOUT 300
  SKIP_RETURN_CODE 125)

# test-harness records assertion failures and aborted files in its output
# but batch-test-emacs currently exits 0 for both; every globbed harness
# test above carries FAIL_REGULAR_EXPRESSION "FAIL:|aborted" so ctest fails
# on the harness's own failure markers rather than trusting exit status.
add_test(NAME xemacs_build_fixture
  COMMAND ${CMAKE_COMMAND} --build "${CMAKE_BINARY_DIR}" --target build-all)
set_tests_properties(xemacs_build_fixture PROPERTIES
  TIMEOUT 1800
  FIXTURES_SETUP xemacs_build)

if(HAVE_MODULES AND TARGET xemacs-modules)
  # Pass built module names comma-separated to module-tests.el.
  get_property(_module_names GLOBAL PROPERTY XEMACS_MODULE_TARGETS)
  string(REPLACE ";" "," _module_names_csv "${_module_names}")
  add_test(NAME xemacs_modules_fixture
    COMMAND ${CMAKE_COMMAND} --build "${CMAKE_BINARY_DIR}"
      --target xemacs-modules)
  set_tests_properties(xemacs_modules_fixture PROPERTIES
    TIMEOUT 1800
    FIXTURES_SETUP xemacs_modules
    FIXTURES_REQUIRED xemacs_build)
  set_tests_properties(module-tests PROPERTIES
    FIXTURES_REQUIRED xemacs_modules
    ENVIRONMENT "XEMACS_TEST_MODULES=${_module_names_csv}")
endif()

# The GUI gates drive a live frame, so they are labelled `gui' and run through
# a driver that reports SKIP when no display is reachable: without one XEmacs
# falls back to its terminal path and dies on the non-tty stdin ctest gives it,
# which would read as a gate failure on any headless host.  Each gate prints
# "N checks, M failures" and exits 1 when M is nonzero, so the verdict rides on
# the exit status; FAIL: and SKIP: keep a broken run and a skipped one
# distinguishable in the log.
foreach(gui_gate cnfonts-xemacs-gui cnfonts-command-matrix-gui font-layer-gui
		gtk-font-gui gtk-frobbers-gui gtk-font-menu-gui gtk-charset-gui
		xft-rendering-gui gtk-logo-gui)
  add_test(
    NAME "gui-${gui_gate}"
    COMMAND ${CMAKE_COMMAND}
      "-DGATE=${CMAKE_CURRENT_SOURCE_DIR}/${gui_gate}.el"
      "-DXEMACS=${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/${PROGNAME}"
      "-DDIR=${CMAKE_SOURCE_DIR}"
      -P "${CMAKE_CURRENT_SOURCE_DIR}/gui-gate-test.cmake"
  )
  set_tests_properties("gui-${gui_gate}" PROPERTIES
    TIMEOUT 300
    LABELS "gui"
    FIXTURES_REQUIRED xemacs_build
    FAIL_REGULAR_EXPRESSION "FAIL:"
    SKIP_REGULAR_EXPRESSION "SKIP:")
endforeach()

# The menubar first-open gate drives a live GTK frame with XTest: the first
# click / hover / key on a menubar item must open a populated menu, not the
# 240x25 placeholder box (GTK's class handler maps the submenu before XEmacs
# fills it).  The probe is a tiny X client linked against libXtst; without
# Xtst, without a display, or on a non-GTK build the driver reports SKIP.
set(MENUBAR_GATE_PROBE "")
if(HAVE_GTK)
  find_package(X11 QUIET COMPONENTS Xtst)
  if(X11_FOUND AND X11_Xtst_FOUND)
    add_executable(menubar-gtk-probe
      "${CMAKE_CURRENT_SOURCE_DIR}/menubar-gtk-probe.c")
    target_include_directories(menubar-gtk-probe PRIVATE ${X11_INCLUDE_DIR})
    target_link_libraries(menubar-gtk-probe PRIVATE
      ${X11_LIBRARIES} ${X11_Xtst_LIB})
    set(MENUBAR_GATE_PROBE "$<TARGET_FILE:menubar-gtk-probe>")
  endif()
endif()
add_test(
  NAME gui-menubar-first-open
  COMMAND ${CMAKE_COMMAND}
    "-DXEMACS=${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/${PROGNAME}"
    "-DPROBE=${MENUBAR_GATE_PROBE}"
    "-DHAVE_GTK=${HAVE_GTK}"
    "-DSETUP=${CMAKE_CURRENT_SOURCE_DIR}/menubar-first-open-setup.el"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/menubar-first-open-gate.cmake"
)
set_tests_properties(gui-menubar-first-open PROPERTIES
  TIMEOUT 300
  LABELS "gui"
  FIXTURES_REQUIRED xemacs_build
  FAIL_REGULAR_EXPRESSION "FAIL:"
  SKIP_REGULAR_EXPRESSION "SKIP:")

# The reported configuration options must match what was actually compiled.
# Decision from the option-surface audit (#246): not extended —
# system-configuration-options only ever reports menubars/scrollbars/widgets
# (root CMakeLists.txt), so the options deleted by that audit never appeared
# here and FAIL_REGULAR_EXPRESSION needs no new entries. The new
# unsupported-option guards are covered by configure-widget-dialog-guard.
set(EXPECTED_CONFIG_OPTIONS "")
if(HAVE_MENUBARS)
  string(APPEND EXPECTED_CONFIG_OPTIONS " '--with-menubars=${XEMACS_WITH_MENUBARS_TYPE}'")
endif()
if(HAVE_SCROLLBARS)
  string(APPEND EXPECTED_CONFIG_OPTIONS " '--with-scrollbars=${XEMACS_WITH_SCROLLBARS_TYPE}'")
endif()

add_test(
  NAME config-options-truthful
  COMMAND "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/${PROGNAME}"
    -batch -eval "(princ system-configuration-options)"
  WORKING_DIRECTORY "${CMAKE_BINARY_DIR}"
)
set_tests_properties(config-options-truthful PROPERTIES
  TIMEOUT 120
  PASS_REGULAR_EXPRESSION "${EXPECTED_CONFIG_OPTIONS}"
  FAIL_REGULAR_EXPRESSION "--with-mule|--with-widgets|--with-dialogs"
  FIXTURES_REQUIRED xemacs_build
)

  # #247: lisp/config.el must resolve CMake-generated configuration values.
  add_test(
    NAME config-values-blddir
    COMMAND "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/${PROGNAME}"
      -batch -eval "(progn (require 'config) (princ (config-value 'blddir)))"
    WORKING_DIRECTORY "${CMAKE_BINARY_DIR}"
  )
  set_tests_properties(config-values-blddir PROPERTIES
    TIMEOUT 120
    PASS_REGULAR_EXPRESSION "${CMAKE_BINARY_DIR}"
    FIXTURES_REQUIRED xemacs_build
  )

# #266 build gate: the binary must report the GTK font backend exactly as
# this configure said it was built.  The three probes (featurep 'gtk, the
# gtk-set-font-weight primitive, the gtk-fallback-font-name variable) only
# ever link in a HAVE_GTK build, so on a GTK build the answer is "available"
# and on a default build it is "unavailable" — the expected string is
# computed from HAVE_GTK, the feature-echo shape used by
# config-options-truthful.  The probe is a C primitive, not one of the
# frobbers lisp/gtk-faces.el defines in Lisp.
if(HAVE_GTK)
  set(EXPECTED_GTK_FONTS "GTK font backend: available")
else()
  set(EXPECTED_GTK_FONTS "GTK font backend: unavailable")
endif()
add_test(
  NAME gtk-font-backend-gate
  COMMAND "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/${PROGNAME}"
    -batch -eval "(princ (format \"GTK font backend: %s\\n\" (if (and (featurep 'gtk) (fboundp 'gtk-set-font-weight) (boundp 'gtk-fallback-font-name)) \"available\" \"unavailable\")))"
  WORKING_DIRECTORY "${CMAKE_BINARY_DIR}"
)
set_tests_properties(gtk-font-backend-gate PROPERTIES
  TIMEOUT 120
  PASS_REGULAR_EXPRESSION "${EXPECTED_GTK_FONTS}"
  FIXTURES_REQUIRED xemacs_build
)

# One supported build path: no tracked autotools artifacts or VCS-era
# leftovers may drift back in (#227).  Fixture-free: the driver inspects
# `git ls-files` from the source directory and names every offending path.
add_test(
  NAME no-autotools-footprint
  COMMAND "${CMAKE_COMMAND}"
    "-DSRC=${CMAKE_SOURCE_DIR}"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/no-autotools-footprint-test.cmake"
)
set_tests_properties(no-autotools-footprint PROPERTIES
  TIMEOUT 60
  PASS_REGULAR_EXPRESSION "TOTAL: 2 checks, 0 failures")

# The name is historical: this now probes every unsupported-option guard
# (widgets, dialogs, MSW, LDAP, PostgreSQL, DUMP_IN_EXEC) and, since #266,
# the flipped GTK probe (configure must succeed with GTK on).
add_test(
  NAME configure-widget-dialog-guard
  COMMAND "${CMAKE_COMMAND}"
    "-DSRC=${CMAKE_SOURCE_DIR}"
    "-DSCRATCH=${CMAKE_BINARY_DIR}/tests/configure-guard-scratch"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/configure-guard-test.cmake"
)
set_tests_properties(configure-widget-dialog-guard PROPERTIES TIMEOUT 420)

# P2 no-regression performance gate (#175).  The stock dynamic baseline
# binary comes from the P2_BENCH_STOCK environment variable (a path to a
# binary from a stock build); absent, the driver prints SKIP: and the
# test reports skipped, so a default ctest run stays green on hosts
# without a second build.  The driver does its own preflight (comparable
# configure, fresh dumps, distinct binaries) and grades medians over
# randomized paired rounds; a FAIL: line fails the test.
add_test(
  NAME lexbind-perf-gate
  COMMAND "${CMAKE_COMMAND}"
    "-DP2_BENCH=${CMAKE_CURRENT_SOURCE_DIR}/lexbind-p2-bench.el"
    "-DP2_BENCH_P2=${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/${PROGNAME}"
    "-DP2_BENCH_SCRATCH=${CMAKE_BINARY_DIR}/tests/perf-gate-scratch"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/perf-gate-test.cmake"
)
set_tests_properties(lexbind-perf-gate PROPERTIES
  TIMEOUT 1800
  LABELS "perf"
  FIXTURES_REQUIRED xemacs_build
  FAIL_REGULAR_EXPRESSION "FAIL:"
  SKIP_REGULAR_EXPRESSION "SKIP:")

# #242: normative docs must stay truthful to the post-purge tree.  Fixture-
# free: the driver inspects `git ls-files` in the source directory, so a
# token reappearing in any normative doc fails a fresh configure's ctest.
add_test(
  NAME normative-docs-truthful
  COMMAND "${CMAKE_COMMAND}"
    "-DSRC=${CMAKE_SOURCE_DIR}"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/normative-docs-truthful-test.cmake"
)
set_tests_properties(normative-docs-truthful PROPERTIES TIMEOUT 60)

# #246: the generated install report is a flat yes/no summary.  Its
# autoconf-style @if/@else/@endif conditionals were never evaluated by
# configure_file, so every entry printed both answers and the literal
# @if(...)@ tokens.  Fixture-free: greps the built artifact for any
# leftover conditional token or duplicated label.
add_test(
  NAME installation-report-truthful
  COMMAND "${CMAKE_COMMAND}"
    "-DArtifact=${CMAKE_BINARY_DIR}/Installation.txt"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/installation-report-truthful-test.cmake"
)
set_tests_properties(installation-report-truthful PROPERTIES
  TIMEOUT 60
  FIXTURES_REQUIRED xemacs_build
)

# Convenience target: `make check` runs ctest
add_custom_target(check
  COMMAND ${CMAKE_CTEST_COMMAND} --output-on-failure
  DEPENDS build-all
  WORKING_DIRECTORY "${CMAKE_BINARY_DIR}"
  COMMENT "Running automated test suite"
)
