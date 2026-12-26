# On Darwin, dynamically loaded modules are linked as bundles whose undefined
# symbols (intern, signal_error, Qnil, defsubr, ...) are resolved against the
# running xemacs executable at load time.  This mirrors autoconf:
#   aclocal.m4 lines 246-248: xcldf='-bundle', xldf='-bundle -bundle_loader ../../src/xemacs'
# and the symbol export on the xemacs binary itself is applied in
# src/CMakeLists.txt via ENABLE_EXPORTS.
function(xemacs_apply_darwin_bundle_loader target)
  if(APPLE)
    target_link_options(${target} PRIVATE
      "-bundle_loader" "$<TARGET_FILE:xemacs>"
    )
    # xemacs must be built before modules link, since bundle_loader requires
    # the binary to exist on disk at link time (ld resolves it immediately).
    add_dependencies(${target} xemacs)
  endif()
endfunction()

# Generate the module init file (emodule_* metadata, docs_of_*, coding) with
# the canonical ellcc --mode=init flow, then build the module from it.
function(xemacs_add_module name)
  cmake_parse_arguments(MOD "" "SRC;VERSION;TITLE" "" ${ARGN})
  if(NOT MOD_SRC OR NOT MOD_VERSION OR NOT MOD_TITLE)
    message(FATAL_ERROR
      "xemacs_add_module(${name}) requires SRC, VERSION and TITLE")
  endif()

  set(init_c "${CMAKE_CURRENT_BINARY_DIR}/${name}_i.c")

  add_custom_command(
    OUTPUT "${init_c}"
    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/${MOD_SRC}"
            "${CMAKE_BINARY_DIR}/lisp/config-values.el"
            "${CMAKE_SOURCE_DIR}/lisp/ellcc.el"
            "${CMAKE_SOURCE_DIR}/lisp/make-docfile.el"
            "${CMAKE_SOURCE_DIR}/lisp/config.el"
            "${CMAKE_SOURCE_DIR}/src/emodules.h"
    COMMAND ${CMAKE_COMMAND} -E env "XEMACS_SOURCE_DIRECTORY=${CMAKE_SOURCE_DIR}"
      "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/${PROGNAME}"
      -no-packages -no-configured-paths -batch
      --script "${CMAKE_BINARY_DIR}/lisp/ellcc.elc" --
      "--mode=init" "--mod-output=${init_c}"
      "--mod-name=${name}" "--mod-version=${MOD_VERSION}"
      "--mod-title=${MOD_TITLE}"
      "${CMAKE_CURRENT_SOURCE_DIR}/${MOD_SRC}"
    COMMENT "Generating module init for ${name}"
    VERBATIM
  )

  add_library(${name} MODULE
    "${CMAKE_CURRENT_SOURCE_DIR}/${MOD_SRC}"
    "${init_c}"
  )

  # Needs the built xemacs, compiled ellcc.elc, early-compiled
  # make-docfile.elc, and module autoloads, all ready after build-all.
  add_dependencies(${name} build-all)

  target_include_directories(${name} PRIVATE
    "${CMAKE_SOURCE_DIR}/src"
    "${CMAKE_BINARY_DIR}/src"
  )

  # The module sources include src/emodules.h, which pulls in
  # src/lstream.h -> src/tls.h -> <openssl/ssl.h> under HAVE_OPENSSL, and
  # src/lisp.h -> src/number.h -> src/number-openssl.h -> <openssl/bn.h>
  # under WITH_OPENSSL_BIGNUM.  Modules do not link xemacs-core, so they
  # cannot inherit its include directories.
  xemacs_add_openssl_includes(${name} PRIVATE)

  # Match the defines ellcc uses when compiling modules.
  target_compile_definitions(${name} PRIVATE
    HAVE_CONFIG_H
    EMACS_MODULE
    XEMACS_MODULE
    xemacs
    emacs
  )

  set_target_properties(${name} PROPERTIES
    PREFIX ""
    OUTPUT_NAME "${name}"
  )

  xemacs_apply_darwin_bundle_loader(${name})

  install(TARGETS ${name}
    LIBRARY DESTINATION ${INST_MODULEDIR}
    COMPONENT Libraries
  )

  set_property(GLOBAL APPEND PROPERTY XEMACS_MODULE_TARGETS "${name}")
endfunction()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/base64/base64.c")
  xemacs_add_module(base64
    SRC base64/base64.c
    VERSION 1.0.0
    TITLE "Encode objects in Base 64")
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/zlib/zlib.c" AND HAVE_ZLIB)
  xemacs_add_module(zlib
    SRC zlib/zlib.c
    VERSION 1.0.4
    TITLE "ZLIB compression library interface")
  target_link_libraries(zlib PRIVATE ${ZLIB_LIBRARIES})
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/ldap/eldap.c" AND HAVE_LDAP)
  xemacs_add_module(eldap
    SRC ldap/eldap.c
    VERSION 1.0.0
    TITLE "LDAP Client Interface for XEmacs")
  target_link_libraries(eldap PRIVATE ${LDAP_LIBRARIES})
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/postgresql/postgresql.c" AND HAVE_POSTGRESQL)
  xemacs_add_module(postgresql
    SRC postgresql/postgresql.c
    VERSION 1.0.0
    TITLE "PostgreSQL Client Interface for XEmacs")
  target_link_libraries(postgresql PRIVATE ${PostgreSQL_LIBRARIES})
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/canna/canna_api.c" AND HAVE_CANNA)
  xemacs_add_module(canna_api
    SRC canna/canna_api.c
    VERSION 0.5.0
    TITLE "Module wrapping Canna libraries for XEmacs")
  target_link_libraries(canna_api PRIVATE ${CANNA_LIBRARIES})
endif()

get_property(_module_targets GLOBAL PROPERTY XEMACS_MODULE_TARGETS)
if(_module_targets)
  add_custom_target(xemacs-modules DEPENDS ${_module_targets})
endif()

# Module autoloads (generated during build)
install(CODE "
  if(EXISTS \"${CMAKE_CURRENT_BINARY_DIR}/auto-autoloads.el\")
    file(INSTALL DESTINATION \"\${CMAKE_INSTALL_PREFIX}/${INST_MODULEDIR}\"
      TYPE FILE FILES \"${CMAKE_CURRENT_BINARY_DIR}/auto-autoloads.el\")
  endif()
  if(EXISTS \"${CMAKE_CURRENT_BINARY_DIR}/auto-autoloads.elc\")
    file(INSTALL DESTINATION \"\${CMAKE_INSTALL_PREFIX}/${INST_MODULEDIR}\"
      TYPE FILE FILES \"${CMAKE_CURRENT_BINARY_DIR}/auto-autoloads.elc\")
  endif()
" COMPONENT Runtime)
