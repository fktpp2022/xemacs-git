;;; gtk-charset-gui.el --- per-charset font selection on a live GTK device
;;;   (GUI gate, ticket #270)

;; Copyright (C) 2026 XEmacs Development Team

;; This file is part of XEmacs.

;; XEmacs is free software: you can redistribute it and/or modify it
;; under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; XEmacs is distributed in the hope that it will be useful, but
;; WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
;; General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with XEmacs.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; The live-frame half of ticket #270: on a GTK build, a face font set
;; under a two-dimensional tag-set resolves per charset to a font that
;; actually covers the charset, via PangoCoverage (the Pango twin of
;; the X backend's fontconfig coverage test).  The charset's own font
;; is the covering one, and the plain font keeps serving charsets no
;; tag selects:
;;
;;     xemacs -no-init-file -no-site-file -l tests/gtk-charset-gui.el
;;
;; Exits 0 when every check passes, 1 otherwise.  On a build without a
;; graphical frame, without a GTK device, or without a CJK family
;; installed to probe coverage with, the gate prints SKIP and exits 0
;; (ctest's SKIP_REGULAR_EXPRESSION picks it up).

;;; Code:

(load (expand-file-name "cnfonts-gui-harness"
			(file-name-directory
			 (or load-file-name buffer-file-name))))
(require 'font)

;; In an interactive XEmacs `standard-output' is the echo area, where the
;; results would be invisible.
(setq standard-output 'external-debugging-output)

(defun gtk-charset-gui-skip (format-string &rest args)
  "Print a SKIP line for this gate and exit successfully."
  (princ (apply #'format (concat "SKIP: " format-string "\n") args))
  (kill-emacs 0))

(defun gtk-charset-gui-cjk-family (device)
  "Return an installed CJK family name on DEVICE, or nil.
`font-family-list' has no row for a gtk device, so the families are
recovered from `font-list', whose entries spell a family and a face
name (the face is the last space-separated word)."
  (let ((families
	 (delq nil
	       (mapcar #'(lambda (name)
			    (let ((i (string-match " [^ ]*$" name)))
			      (and i (substring name 0 i))))
		       (font-list "*" device)))))
	(result nil))
    (dolist (family families)
      (when (and (null result)
		 (string-match "CJK\\|AR PL\\|Baekmuk\\|WenQuanYi" family))
	(setq result family)))
    result))

(defun gtk-charset-gui-run ()
  "Run the checks; failures are counted in the harness globals."
  (let ((device (selected-device)))
    (unless (eq (device-type device) 'gtk)
      (gtk-charset-gui-skip
       "the selected device is a %s device; this gate needs a GTK build"
       (device-type device)))
    (let ((cjk (gtk-charset-gui-cjk-family device)))
      (unless (and cjk (find-charset 'chinese-gb2312))
	(gtk-charset-gui-skip
	 "no CJK family and chinese-gb2312 to probe coverage with"))
      ;; The plain font must not cover the probe charset: if it did,
      ;; the initial-stage coverage test would accept it and the tagged
      ;; font would be unreachable, so the first check below could
      ;; never disagree with the second one.
      (let ((face (make-face 'gtk-charset-gui-face)))
	(set-face-font face "DejaVu Sans 14" device)
	(set-face-font face (format "%s 14" cjk) device
		       '(two-dimensional final))
	(cnfonts-gui-check
	 `(equal (list ,cjk)
		 (font-family
		  (font-create-object
		   (face-font-name face device 'chinese-gb2312)
		   device)))
	 "a two-dimensional tag-set resolves the charset to a covering font")
	(cnfonts-gui-check
	 `(equal (list "DejaVu Sans")
		 (font-family
		  (font-create-object
		   (face-font-name face device 'ascii)
		   device)))
	 "the plain font still serves charsets no tag selects")))))

(cnfonts-gui-finish 'gtk-charset-gui-run)

;;; gtk-charset-gui.el ends here
