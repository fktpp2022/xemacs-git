;;; gtk-frobbers-gui.el --- live-frame checks for the gtk face frobbers (ticket #269)

;; Copyright (C) 2026 XEmacs Development Team

;; This file is part of XEmacs.

;; XEmacs is free software: you can redistribute it and/or modify it
;; under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or (at your
;; option) any later version.

;; XEmacs is distributed in the hope that it will be useful, but WITHOUT
;; ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
;; FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
;; for more details.

;; You should have received a copy of the GNU General Public License
;; along with XEmacs.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; The live-frame half of the gtk face frobbers' verification plan
;; (ticket #269).  The frobbers the gtk row of the `make-face-*' FROB-MAPPING
;; plists names (lisp/faces.el) spell Pango font descriptions: they frob the
;; weight and the slant in Pango vocabulary rather than surgery on XLFD
;; fields, and they move on to the next candidate weight when the first one
;; is rejected, the way the x backend does.
;;
;;     xemacs -no-init-file -no-site-file -l tests/gtk-frobbers-gui.el
;;
;; On a GTK build the selected device is a gtk device and the face checks run
;; against it.  On any other build the frobbers need a gtk device, so the
;; gate reports SKIP instead of failing.
;;
;; Exits 0 when every check passes, 1 otherwise.

;;; Code:

(load (expand-file-name "cnfonts-gui-harness"
			(file-name-directory
			 (or load-file-name buffer-file-name))))
(require 'font)

;; In an interactive XEmacs `standard-output' is the echo area, where the
;; results would be invisible.
(setq standard-output 'external-debugging-output)

(cnfonts-gui-finish
 (lambda ()
   (unless (eq (device-type (selected-device)) 'gtk)
     (princ (format
	     "SKIP: the selected device is a %s device; the gtk frobbers need a GTK build\n"
	     (device-type (selected-device))))
     (kill-emacs 0))

   ;;; The frobbers spell Pango descriptions

   (cnfonts-gui-check
    '(equal "DejaVu Sans Bold 14"
	    (gtk-make-font-bold "DejaVu Sans 14" (selected-device)))
    "bold spells the Pango Bold weight word")

   (cnfonts-gui-check
    '(let ((name (gtk-make-font-italic "DejaVu Sans 14" (selected-device))))
       (and (string-match "\\`DejaVu Sans \\(Italic\\|Oblique\\) 14\\'" name)
	    (not (string-match "Bold" name))))
    "italic spells a Pango style word and keeps the family and size")

   (cnfonts-gui-check
    '(let ((name (gtk-make-font-bold-italic "DejaVu Sans 14" (selected-device))))
       (string-match "\\`DejaVu Sans Bold \\(Italic\\|Oblique\\) 14\\'" name))
    "bold-italic spells both a weight word and a style word")

   (cnfonts-gui-check
    '(equal "DejaVu Sans Medium 14"
	    (gtk-make-font-unbold "DejaVu Sans Bold 14" (selected-device)))
    "unbold replaces the Bold word by the Pango Medium word")

   (cnfonts-gui-check
    '(equal "DejaVu Sans Bold 14"
	    (gtk-make-font-unitalic "DejaVu Sans Bold Italic 14" (selected-device)))
    "unitalic drops the style word and keeps the weight word")

   ;;; The next candidate is tried when the first one is rejected

   (cnfonts-gui-check
    '(let ((asked nil))
       (flet ((try-font-name (name &optional _device)
                  (push name asked)
                  (and (string-match "SemiBold" name) name)))
	 (equal "DejaVu Sans SemiBold 14"
		(gtk-make-font-bold "DejaVu Sans 14" (selected-device)))))
    "bold moves on to the next weight word when the first is rejected")

   (cnfonts-gui-check
    '(let ((asked 0))
       (flet ((try-font-name (name &optional _device)
                  (setq asked (1+ asked))
                  nil))
	 (and (null (gtk-make-font-bold "DejaVu Sans 14" (selected-device)))
	      (= asked 3))))
    "bold returns nil when no weight word is accepted, after trying each")

   ;;; The face frobbed through `make-face-*' renders a changed font

   ;; These run in order on the `default' face, each one reading the state
   ;; the previous one left behind.
   (cnfonts-gui-check
    '(let* ((dev (selected-device))
	   (upright (let ((tn nil))
		      (set-face-font 'default "DejaVu Sans 14" 'global '(gtk))
		      (font-truename (face-property 'default 'font) dev))))
       (make-face-bold 'default)
       (let ((bold (font-truename (face-property 'default 'font) dev)))
	 (and (not (string-match "Bold" upright))
	      (string-match "Bold" bold)
	      (not (string= upright bold)))))
    "make-face-bold renders a bold face on the live gtk frame")

   (cnfonts-gui-check
    '(let* ((dev (selected-device))
	   (bold (font-truename (face-property 'default 'font) dev)))
       (make-face-unbold 'default)
       (let ((upright (font-truename (face-property 'default 'font) dev)))
	 (and (string-match "Bold" bold)
	      (not (string-match "Bold" upright))
	      (not (string= upright bold)))))
    "make-face-unbold renders the non-bold face again")

   (cnfonts-gui-check
    '(let* ((dev (selected-device))
	   (upright (font-truename (face-property 'default 'font) dev)))
       (make-face-italic 'default)
       (let ((slanted (font-truename (face-property 'default 'font) dev)))
	 (and (not (string-match "Italic\\|Oblique" upright))
	      (string-match "Italic\\|Oblique" slanted)
	      (not (string= slanted upright)))))
    "make-face-italic renders a slanted face")

   (cnfonts-gui-check
    '(let* ((dev (selected-device))
	   (slanted (font-truename (face-property 'default 'font) dev)))
       (make-face-unitalic 'default)
       (let ((upright (font-truename (face-property 'default 'font) dev)))
	 (and (string-match "Italic\\|Oblique" slanted)
	      (not (string-match "Italic\\|Oblique" upright))
	      (not (string= upright slanted)))))
    "make-face-unitalic renders the upright face again")))

;;; gtk-frobbers-gui.el ends here