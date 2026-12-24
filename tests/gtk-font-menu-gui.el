;;; gtk-font-menu-gui.el --- live-frame checks for the gtk font menu (GUI build only)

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

;; The live-frame checks for ticket #268: on a GTK device the font menu
;; must be populated from genuine Pango descriptions, and selecting an
;; entry must apply that font to the default face.
;;
;;     xemacs -no-init-file -no-site-file -l tests/gtk-font-menu-gui.el
;;
;; `cnfonts-gui-finish' prints SKIP and exits 0 when there is no graphical
;; frame (the ctest driver also SKIPs when no display is reachable).  On a
;; non-GTK build there is no gtk device to query, so this gate SKIPs there
;; too.  Exits 0 when every check passes, 1 otherwise.

;;; Code:

(load (expand-file-name "cnfonts-gui-harness"
			(file-name-directory
			 (or load-file-name buffer-file-name))))
(require 'font)
(require 'font-menu)
(require 'gtk-font-menu)
(require 'cus-face)

;; In an interactive XEmacs `standard-output' is the echo area, where the
;; results would be invisible.
(setq standard-output 'external-debugging-output)

(cnfonts-gui-finish
 (lambda ()
   (if (not (eq (device-type (selected-device)) 'gtk))
       (progn
	 (princ (format
		 "SKIP: the selected device is a %s device; the gtk font menu needs a GTK build\n"
		 (device-type (selected-device))))
	 (kill-emacs 0))
     (let ((device (selected-device)))
       (let ((names (font-list "*" device)))

	 (cnfonts-gui-check 'names
			    "the gtk font list is non-empty")

	 (cnfonts-gui-check
	  '(every #'(lambda (name)
		      (and (stringp name)
			   (not (eq ?- (aref name 0)))
			   (car (font-family
				 (gtk-font-create-object name)))))
		  names)
	  "the listed fonts are Pango descriptions, not XLFDs"))

       (let ((dcache (gtk-reset-device-font-menus device)))
	 (cnfonts-gui-check '(consp (aref dcache 1))
			    "the font menu lists families")

	 ;; Select the family the gate prefers if it is present, else the
	 ;; first listed family, and check the choice lands on the default
	 ;; face's font.
	 (let* ((families (mapcar #'(lambda (item) (aref item 0))
				  (aref dcache 1)))
		(family (or (car (member "DejaVu Sans" families))
			    (car families)))
		(idx (and family (position family families :test 'equal)))
		(item (and idx (aref (aref dcache 1) idx))))
	   (if (null item)
	       (princ "SKIP: no selectable family to apply\n")
	     (eval (aref item 1))
	     (cnfonts-gui-check
	      '(equal (list family)
		      (font-family
		       (gtk-font-create-object
			(face-font-name 'default device)
			device)))
	      "selecting a family applies it to the default face"))))))))
