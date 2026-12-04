# Driver for the P2 no-regression performance gate (#175):
#   cmake -DP2_BENCH=<bench .el> -DP2_BENCH_P2=<p2 binary>
#         -DP2_BENCH_STOCK=<stock binary> [-DP2_BENCH_ROUNDS=N]
#         -DP2_BENCH_SCRATCH=<dir> -P perf-gate-test.cmake
#
# P2_BENCH_STOCK may instead come from the environment; when neither is
# set the gate prints a SKIP: line and exits clean, so a default ctest run
# stays green on hosts without a baseline.  ctest turns that SKIP: line into
# a skipped test via SKIP_REGULAR_EXPRESSION (the gui-gate convention).
#
# Stages: (1) preflight -- the two binaries must be comparable (same
# configure options, a fresh dump beside each, not byte-identical);
# (2) paired run -- compile the benchmark ONCE with the stock binary so
# both run byte-identical bytecode, then N rounds of both binaries in
# randomized order; (3) grade -- median of varref/arith and varset/arith
# over the rounds; P2 must not exceed stock by more than 5%.
#
# Every FAIL prints a "FAIL:" line and exits nonzero (ctest marks it
# failed); the SKIP prints a "SKIP:" line and exits clean.
#
# ponytail: no CPU pinning -- paired same-round runs plus a 25-round
# median kept the landing stable to ~1-2%; add taskset if a noisier
# host ever flips the verdict.

if(NOT DEFINED P2_BENCH OR NOT DEFINED P2_BENCH_P2 OR NOT DEFINED P2_BENCH_SCRATCH)
  message(FATAL_ERROR
    "Usage: cmake -DP2_BENCH=<bench .el> -DP2_BENCH_P2=<p2 binary>"
    " -DP2_BENCH_STOCK=<stock binary> [-DP2_BENCH_ROUNDS=N]"
    " -DP2_BENCH_SCRATCH=<dir> -P perf-gate-test.cmake")
endif()

if(NOT DEFINED P2_BENCH_STOCK)
  if(DEFINED ENV{P2_BENCH_STOCK} AND NOT "$ENV{P2_BENCH_STOCK}" STREQUAL "")
    set(P2_BENCH_STOCK "$ENV{P2_BENCH_STOCK}")
  else()
    message("SKIP: P2_BENCH_STOCK is unset; no stock dynamic baseline binary provided")
    return()
  endif()
endif()

if(NOT DEFINED P2_BENCH_ROUNDS)
  if(DEFINED ENV{P2_BENCH_ROUNDS} AND NOT "$ENV{P2_BENCH_ROUNDS}" STREQUAL "")
    set(P2_BENCH_ROUNDS "$ENV{P2_BENCH_ROUNDS}")
  else()
    set(P2_BENCH_ROUNDS 25)
  endif()
endif()

set(P2_BENCH_BUDGET 5) # percent P2 may exceed stock on a median ratio

# ---- helpers ------------------------------------------------------------

# Run BINARY with ARGS; capture stdout+stderr into <out_var>_text and
# exit status into <out_var>_res.
function(_pg_run out_var binary)
  set(args ${ARGN})
  execute_process(
    COMMAND "${binary}" ${args}
    OUTPUT_VARIABLE out
    ERROR_VARIABLE err
    RESULT_VARIABLE res)
  set(${out_var}_text "${out}${err}" PARENT_SCOPE)
  set(${out_var}_res "${res}" PARENT_SCOPE)
endfunction()

# "1.234" -> 1234 (integer milli-units, so grading stays in math(EXPR)).
function(_pg_milli out_var dec)
  string(REPLACE "." ";" parts "${dec}")
  list(LENGTH parts n)
  list(GET parts 0 intpart)
  if(n GREATER 1)
    list(GET parts 1 frac)
  else()
    set(frac "0")
  endif()
  string(LENGTH "${frac}" fl)
  while(fl LESS 3)
    set(frac "${frac}0")
    math(EXPR fl "${fl}+1")
  endwhile()
  string(SUBSTRING "${frac}" 0 3 frac)
  math(EXPR m "${intpart} * 1000 + ${frac}")
  set(${out_var} "${m}" PARENT_SCOPE)
endfunction()

# 1234 -> "1.234"
function(_pg_secs out_var milli)
  math(EXPR ip "${milli} / 1000")
  math(EXPR fr "${milli} % 1000")
  set(v "${ip}.")
  if(fr LESS 100)
    set(v "${v}0")
  endif()
  if(fr LESS 10)
    set(v "${v}0")
  endif()
  set(${out_var} "${v}${fr}" PARENT_SCOPE)
endfunction()

# Median of the integer list passed BY NAME (upper-middle element; the
# default round count is odd, so it is the true median).  Values are
# zero-padded to a common width before the lexicographic sort so the
# order is numeric (CMake's list SORT has no numeric mode pre-3.30).
function(_pg_median out_var lst)
  set(vals ${lst})
  list(LENGTH vals len)
  if(len EQUAL 0)
    set(${out_var} "" PARENT_SCOPE)
    return()
  endif()
  set(width 0)
  foreach(val IN LISTS vals)
    string(LENGTH "${val}" vlen)
    if(vlen GREATER width)
      set(width ${vlen})
    endif()
  endforeach()
  foreach(val IN LISTS vals)
    string(LENGTH "${val}" vlen)
    while(vlen LESS width)
      set(val "0${val}")
      string(LENGTH "${val}" vlen)
    endwhile()
    list(APPEND padded "${val}")
  endforeach()
  list(SORT padded)
  math(EXPR mid "${len} / 2")
  list(GET padded ${mid} m)
  # Strip the padding zeros.  The regex must consume at least one digit
  # (CMake rejects zero-length matches), and needs one after the zeros so
  # a bare "0" is left alone; the values are positive ratios, never 0000.
  string(REGEX REPLACE "^0+([0-9])" "\\1" m "${m}")
  set(${out_var} "${m}" PARENT_SCOPE)
endfunction()

# ---- preflight ----------------------------------------------------------

# Preflight one binary: exists, runs, carries a fresh dump.  Returns its
# system-configuration-options text in <out_var>, and its runtime
# error-checking setting in <out_var>_errc.
function(_pg_preflight which binary out_var)
  if(NOT EXISTS "${binary}")
    message(FATAL_ERROR "FAIL: ${which} binary does not exist: ${binary}")
  endif()
  _pg_run(conf "${binary}" -batch -no-site-file
    -eval "(princ system-configuration-options)")
  if(NOT conf_res EQUAL 0)
    message(FATAL_ERROR "FAIL: ${which} binary does not run -batch: ${conf_text}")
  endif()
  # system-configuration-options does NOT record XEMACS_WITH_ERROR_CHECKING,
  # so two builds that differ only in error checking print the same string
  # yet run at very different speeds -- the documented fake-3x-speedup trap.
  # internal-error-checking is the runtime value that actually differs.
  _pg_run(errc "${binary}" -batch -no-site-file
    -eval "(princ (if internal-error-checking \"on\" \"off\"))")
  get_filename_component(dmp_dir "${binary}" DIRECTORY)
  set(dmp "${dmp_dir}/xemacs.dmp")
  if(NOT EXISTS "${dmp}")
    message(FATAL_ERROR "FAIL: ${which} binary has no dump beside it: ${dmp}")
  endif()
  file(TIMESTAMP "${binary}" bin_ts)
  file(TIMESTAMP "${dmp}" dmp_ts)
  if(dmp_ts STRLESS bin_ts)
    message(FATAL_ERROR "FAIL: ${which} dump is stale (binary ${bin_ts},"
      " dump ${dmp_ts}) -- rebuild with `make build-all', not `make xemacs'")
  endif()
  set(${out_var} "${conf_text}" PARENT_SCOPE)
  set(${out_var}_errc "${errc_text}" PARENT_SCOPE)
endfunction()

_pg_preflight(P2 "${P2_BENCH_P2}" P2_conf_text)
_pg_preflight(STOCK "${P2_BENCH_STOCK}" STOCK_conf_text)

if(NOT P2_conf_text STREQUAL STOCK_conf_text)
  message(FATAL_ERROR "FAIL: configuration mismatch -- the two binaries are not comparable:\n"
    "FAIL:   P2:    ${P2_conf_text}\nFAIL:   stock: ${STOCK_conf_text}")
endif()

if(NOT P2_conf_text_errc STREQUAL STOCK_conf_text_errc)
  message(FATAL_ERROR "FAIL: error-checking mismatch -- the two binaries are not comparable:\n"
    "FAIL:   P2 error-checking: ${P2_conf_text_errc}, stock: ${STOCK_conf_text_errc}\n"
    "FAIL:   (an instrumented build against a plain one reads as a huge speedup)")
endif()

file(MD5 "${P2_BENCH_P2}" p2_md5)
file(MD5 "${P2_BENCH_STOCK}" stock_md5)
if(p2_md5 STREQUAL stock_md5)
  message(FATAL_ERROR "FAIL: the two binaries are byte-identical (${p2_md5}) --"
    " that is a comparison of nothing; a variant build tree compiled the wrong source")
endif()

message("PASS: preflight (config parity, fresh dumps, distinct binaries)")

# ---- paired run ---------------------------------------------------------

file(MAKE_DIRECTORY "${P2_BENCH_SCRATCH}")
get_filename_component(bench_name "${P2_BENCH}" NAME)
set(bench_el "${P2_BENCH_SCRATCH}/${bench_name}")
# byte-compile-file writes FOO.elc for FOO.el (it replaces the extension,
# it does not append another one).
string(REGEX REPLACE "\\.el$" ".elc" bench_elc "${bench_el}")
# Copy to scratch so the .elc stays out of the source tree; the benchmark
# source itself is reused unchanged.
file(COPY "${P2_BENCH}" DESTINATION "${P2_BENCH_SCRATCH}")

# Compile the benchmark once with the stock binary; the key check is the
# .elc artifact (xemacs -batch exits 0 even with warnings).
_pg_run(bench_build "${P2_BENCH_STOCK}" -batch -no-site-file
  -eval "(byte-compile-file \"${bench_el}\")")
if(NOT EXISTS "${bench_elc}")
  message(FATAL_ERROR "FAIL: stock binary could not byte-compile the benchmark:"
    " ${bench_build_text}")
endif()

set(p2_varref "")
set(p2_varset "")
set(stock_varref "")
set(stock_varset "")

foreach(round RANGE 1 ${P2_BENCH_ROUNDS})
  string(RANDOM LENGTH 1 ALPHABET "01" coin)
  if(coin STREQUAL "0")
    set(order p2 stock)
  else()
    set(order stock p2)
  endif()
  foreach(which IN LISTS order)
    if(which STREQUAL "p2")
      set(bin "${P2_BENCH_P2}")
    else()
      set(bin "${P2_BENCH_STOCK}")
    endif()
    _pg_run(run "${bin}" -batch -no-site-file -l "${bench_elc}")
    string(REGEX MATCH "varref/arith[ \t]*([0-9]+\\.?[0-9]*)" mref "${run_text}")
    set(m "${CMAKE_MATCH_1}")
    string(REGEX MATCH "varset/arith[ \t]*([0-9]+\\.?[0-9]*)" mset "${run_text}")
    set(v "${CMAKE_MATCH_1}")
    if(m STREQUAL "" OR v STREQUAL "")
      message(FATAL_ERROR "FAIL: ${which} run (round ${round}) produced no ratio output:"
        " ${run_text}")
    endif()
    _pg_milli(m "${m}")
    _pg_milli(v "${v}")
    list(APPEND ${which}_varref "${m}")
    list(APPEND ${which}_varset "${v}")
  endforeach()
endforeach()

# ---- grade --------------------------------------------------------------

set(failed 0)
foreach(ratio varref varset)
  _pg_median(stock_m "${stock_${ratio}}")
  _pg_median(p2_m "${p2_${ratio}}")
  math(EXPR budget "${stock_m} * (100 + ${P2_BENCH_BUDGET}) / 100")
  _pg_secs(stock_s "${stock_m}")
  _pg_secs(p2_s "${p2_m}")
  math(EXPR delta_pm "(${p2_m} - ${stock_m}) * 1000 / ${stock_m}")
  if(p2_m GREATER budget)
    set(failed 1)
    message("FAIL: ${ratio}/arith: stock ${stock_s}, P2 ${p2_s},"
      " delta ${delta_pm} permille -- over the +${P2_BENCH_BUDGET}% budget")
  else()
    message("PASS: ${ratio}/arith: stock ${stock_s}, P2 ${p2_s},"
      " delta ${delta_pm} permille (budget +${P2_BENCH_BUDGET}%)")
  endif()
endforeach()

if(failed)
  message(FATAL_ERROR "FAIL: P2 exceeds the no-regression budget")
endif()
message("PASS: P2 within the no-regression budget (${P2_BENCH_ROUNDS} rounds, medians)")
