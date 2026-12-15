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
function(xemacs_add_module target)
  cmake_parse_arguments(MOD "" "SRC;NAME;VERSION;TITLE" "" ${ARGN})
  if(NOT MOD_SRC OR NOT MOD_NAME OR NOT MOD_VERSION OR NOT MOD_TITLE)
    message(FATAL_ERROR
      "xemacs_add_module(${target}) requires SRC, NAME, VERSION and TITLE")
  endif()

  set(init_c "${CMAKE_CURRENT_BINARY_DIR}/${MOD_NAME}_i.c")

  add_custom_command(
    OUTPUT "${init_c}"
    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/${MOD_SRC}"
            "${CMAKE_BINARY_DIR}/lib-src/config.values"
    COMMAND ${CMAKE_COMMAND} -E env "XEMACS_SOURCE_DIRECTORY=${CMAKE_SOURCE_DIR}"
      "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/${PROGNAME}"
      -no-packages -no-configured-paths -batch
      --script "${CMAKE_BINARY_DIR}/lisp/ellcc.elc" --
      "--mode=init" "--mod-output=${init_c}"
      "--mod-name=${MOD_NAME}" "--mod-version=${MOD_VERSION}"
      "--mod-title=${MOD_TITLE}"
      "${CMAKE_CURRENT_SOURCE_DIR}/${MOD_SRC}"
    COMMENT "Generating module init for ${MOD_NAME}"
    VERBATIM
  )

  add_library(${target} MODULE
    "${CMAKE_CURRENT_SOURCE_DIR}/${MOD_SRC}"
    "${init_c}"
  )

  # Needs the built xemacs, compiled ellcc.elc, early-compiled
  # make-docfile.elc, and module autoloads, all ready after build-all.
  add_dependencies(${target} build-all)

  target_include_directories(${target} PRIVATE
    "${CMAKE_SOURCE_DIR}/src"
    "${CMAKE_BINARY_DIR}/src"
  )

  # Match the defines ellcc uses when compiling modules.
  target_compile_definitions(${target} PRIVATE
    HAVE_CONFIG_H
    EMACS_MODULE
    XEMACS_MODULE
    xemacs
    emacs
  )

  set_target_properties(${target} PROPERTIES
    PREFIX ""
    OUTPUT_NAME "${MOD_NAME}"
  )

  xemacs_apply_darwin_bundle_loader(${target})

  install(TARGETS ${target}
    LIBRARY DESTINATION ${INST_MODULEDIR}
    COMPONENT Libraries
  )
endfunction()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/base64/base64.c")
  xemacs_add_module(base64
    SRC base64/base64.c
    NAME base64
    VERSION 1.0.0
    TITLE "Encode objects in Base 64")
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/zlib/zlib.c" AND HAVE_ZLIB)
  xemacs_add_module(zlib
    SRC zlib/zlib.c
    NAME zlib
    VERSION 1.0.4
    TITLE "ZLIB compression library interface")
  target_link_libraries(zlib PRIVATE ${ZLIB_LIBRARIES})
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/ldap/eldap.c" AND HAVE_LDAP)
  xemacs_add_module(ldap
    SRC ldap/eldap.c
    NAME eldap
    VERSION 1.0.0
    TITLE "LDAP Client Interface for XEmacs")
  target_link_libraries(ldap PRIVATE ${LDAP_LIBRARIES})
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/postgresql/postgresql.c" AND HAVE_POSTGRESQL)
  xemacs_add_module(postgresql
    SRC postgresql/postgresql.c
    NAME postgresql
    VERSION 1.0.0
    TITLE "PostgreSQL Client Interface for XEmacs")
  target_link_libraries(postgresql PRIVATE ${PostgreSQL_LIBRARIES})
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/canna/canna_api.c" AND HAVE_CANNA)
  xemacs_add_module(canna
    SRC canna/canna_api.c
    NAME canna_api
    VERSION 0.5.0
    TITLE "Module wrapping Canna libraries for XEmacs")
  target_link_libraries(canna PRIVATE ${CANNA_LIBRARIES})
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
