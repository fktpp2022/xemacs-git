# Precompute the yes/no strings for cmake/Installation.txt.in.
# configure_file(@ONLY) substitutes @VAR@ only: it cannot evaluate the
# autoconf-style @if/@else/@endif blocks the template used to carry, which
# landed in the output verbatim (every entry printed both "yes" and "no").
# Each entry is one "Label: @REPORT_<var>@" line, fed from the variables
# this file sets.  An unset variable reports "no", which is the truth for
# an unimplemented feature (GTK, MSW, dialogs, widgets, widget types,
# bzip2, mail "pop").

function(set_report_var tpl_var cmake_var)
  if(${cmake_var})
    set(REPORT_${tpl_var} "yes" PARENT_SCOPE)
  else()
    set(REPORT_${tpl_var} "no" PARENT_SCOPE)
  endif()
endfunction()

# Entries whose CMake variable carries the same name as the template label.
foreach(v
    HAVE_X_WINDOWS HAVE_GTK HAVE_MS_WINDOWS HAVE_PNG HAVE_JPEG HAVE_TIFF
    HAVE_GIF HAVE_XPM HAVE_XFACE HAVE_DATABASE HAVE_DB HAVE_GDBM HAVE_XIM
    HAVE_CANNA HAVE_MENUBARS HAVE_SCROLLBARS HAVE_DIALOGS HAVE_TOOLBARS
    HAVE_WIDGETS HAVE_LUCID_WIDGETS HAVE_MOTIF_WIDGETS HAVE_ATHENA_WIDGETS
    HAVE_GTK_WIDGETS HAVE_MSW_WIDGETS HAVE_TTY HAVE_NCURSES HAVE_GPM
    HAVE_XFT HAVE_FONTCONFIG HAVE_ZLIB HAVE_BZIP2 HAVE_MODULES HAVE_SSL
    HAVE_CDE HAVE_DRAGNDROP HAVE_WMCOMMAND HAVE_SESSION DEBUG_XEMACS
    ERROR_CHECK_TYPES MEMORY_USAGE_STATS QUICK_BUILD)
  set_report_var(${v} ${v})
endforeach()

# Entries whose CMake variable was renamed from the autoconf macro:
# "template label=CMake variable".
set(renamed
    HAVE_SOUND=HAVE_NATIVE_SOUND
    HAVE_ALSA=HAVE_ALSA_SOUND
    HAVE_OSS=HAVE_NATIVE_SOUND
    HAVE_NAS=HAVE_NAS_SOUND
    HAVE_ESD=HAVE_ESD_SOUND
    HAVE_GMP=WITH_NUMBER_TYPES
    HAVE_EXTERNAL_WIDGET=EXTERNAL_WIDGET
    HAVE_CLASH_DETECTION=CLASH_DETECTION
    HAVE_XFS=USE_XFONTSET
    EMACS_DUMP_IN_EXEC=XEMACS_WITH_DUMP_IN_EXEC
    EMACS_ASSERT=USE_ASSERTIONS
    HAVE_REL_ALLOC=REL_ALLOC
    HAVE_MAIL_LOCKF=MAIL_LOCK_LOCKF
    HAVE_MAIL_FLOCK=MAIL_LOCK_FLOCK
    HAVE_MAIL_LOCKFILE=MAIL_LOCK_DOT
    HAVE_MAIL_LOCKING=MAIL_LOCK_LOCKING
    HAVE_MAIL_MMDF=MAIL_LOCK_MMDF
    HAVE_MAIL_POP=MAIL_LOCK_POP)

foreach(pair IN LISTS renamed)
  string(REPLACE "=" ";" kv "${pair}")
  list(GET kv 0 tpl)
  list(GET kv 1 var)
  set_report_var(${tpl} ${var})
endforeach()

# The one entry carrying a value, not a flag: "GTK: yes (GTKx.y)".
if(REPORT_HAVE_GTK AND GTK_VERSION)
  set(GTK_REPORT "yes (GTK${GTK_VERSION})")
else()
  set(GTK_REPORT "no")
endif()
