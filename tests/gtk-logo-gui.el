;;; gtk-logo-gui.el --- splash logo gate for graphical builds

;; Copyright (C) 2026 XEmacs Development Team

;; This file is part of XEmacs.

;; XEmacs is free software: you can redistribute it and/or modify it
;; under the terms of the GNU General Public License as published by the
;; Free Software Foundation, either version 3 of the License, or (at
;; your option) any later version.

;; XEmacs is distributed in the hope that it will be useful, but WITHOUT
;; ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
;; FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
;; for more details.

;; You should have received a copy of the GNU General Public License
;; along with XEmacs.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; The startup splash screen inserts the `xemacs-logo' glyph as a
;; begin-glyph (`display-splash-screen' in startup.el).  On a graphical
;; console that glyph must instantiate as a real pixmap, not as the text
;; placeholder "XEmacs <insert spiffy graphic logo here>".  A GTK build
;; without XPM support falls back to that text placeholder, because
;; lisp/gtk-glyphs.el only sets the XPM logo when `(featurep 'xpm)'.
;;
;; Run it against a GUI build on a display:
;;
;;     DISPLAY=:0 build-gtk/bin/xemacs -no-init-file -no-site-file \
;;         -l tests/gtk-logo-gui.el
;;
;; Exits 0 when every check passes, 1 otherwise.  A build with no
;; graphical frame prints SKIP and exits 0.

;;; Code:

(load (expand-file-name "cnfonts-gui-harness"
			(file-name-directory
			 (or load-file-name buffer-file-name))))

;; In an interactive XEmacs `standard-output' is the echo area, where the
;; results would be invisible.
(setq standard-output 'external-debugging-output)

(defun gtk-logo-gui-run ()
  "Check the splash logo glyph instantiates as a pixmap on this device."
  (let ((inst (specifier-instance (glyph-image xemacs-logo)
				  (selected-window))))
    (cnfonts-gui-check
     `(memq (image-instance-type ',inst) '(color-pixmap mono-pixmap))
     (format "xemacs-logo instantiates as a pixmap (got %s)"
	     (image-instance-type inst)))))

;; An interactive XEmacs would otherwise open its debugger and wait, so a
;; broken gate must still report and exit.
(condition-case err
    (cnfonts-gui-finish 'gtk-logo-gui-run)
  (error
   (princ (format "FAIL: %S\n" err))
   (kill-emacs 1)))

;;; gtk-logo-gui.el ends here
