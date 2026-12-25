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

(defun gtk-font-menu-gui-size (name device)
  "Return the point size of the Pango description NAME, or nil.
The menu hands sizes down in points, so a name that carries the wrong
number is a name whose size the font layer reinterpreted -- a
unit-less size reads as pixels."
  (let ((size (and name (font-size (gtk-font-create-object name device)))))
    (and size (truncate (font-spatial-to-canonical size device)))))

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

	 ;; The point size the default face is at before the menu touches
	 ;; it.  The family submenu passes no size, so the menu re-derives
	 ;; this one from the face and hands it back down.
	 (let* ((font-data (gtk-font-menu-font-data 'default dcache))
		(from-family (aref font-data 1))
		(from-size (aref font-data 2)))

	   (cnfonts-gui-check
	    `(and (stringp ,from-family)
		  (numberp ,from-size) (> ,from-size 0)
		  (= ,from-size
		     (gtk-font-menu-gui-size
		      (font-instance-name
		       (gtk-font-menu-load-font ,from-family nil ,from-size
						nil nil))
		      device)))
	    "the font menu keeps the default face's point size")

	   ;; Select the family the gate prefers if it is present, else the
	   ;; first listed family, and check the choice lands on the default
	   ;; face's font, at the same size it was at before.
	   (let* ((families (mapcar #'(lambda (item) (aref item 0))
				    (aref dcache 1)))
		  (family (or (car (member "DejaVu Sans" families))
			      (car families)))
		  (idx (and family (position family families :test 'equal)))
		  (item (and idx (elt (aref dcache 1) idx))))
	     (if (null item)
		 (princ "SKIP: no selectable family to apply\n")
	       (eval (aref item 1))
	       (cnfonts-gui-check
		'(equal (list family)
			(font-family
			 (gtk-font-create-object
			  (face-font-name 'default device)
			  device)))
		"selecting a family applies it to the default face")
	       (cnfonts-gui-check
		`(= ,from-size
		    (gtk-font-menu-gui-size (face-font-name 'default device)
					    device))
		"selecting a family keeps the default face's point size")))

	   ;; A size submenu entry carries a point size; picking it must
	   ;; leave the default face at that size, not at its pixel twin.
	   (let* ((sizes (mapcar #'(lambda (item) (aref item 0))
				 (aref dcache 2)))
		  (want (car (member (if (and (numberp from-size)
					      (= from-size 14))
					 "12"
				       "14")
				       sizes)))
		  (idx (and want (position want sizes :test 'equal)))
		  (item (and idx (elt (aref dcache 2) idx))))
	     (if (null item)
		 (princ "SKIP: no selectable size to apply\n")
	       (eval (aref item 1))
	       (cnfonts-gui-check
		`(= ,(string-to-int want)
		    (gtk-font-menu-gui-size (face-font-name 'default device)
					    device))
		"selecting a size applies that point size to the default face")))))))))
