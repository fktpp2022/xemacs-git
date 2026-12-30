;;; gtk-font-gui.el --- live-frame checks for the gtk font layer (GUI build only)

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

;; The live-frame half of the gtk font layer's verification plan (ticket
;; #267).  The batch gate (tests/automated/gtk-font-tests.el) covers the
;; mapping and the round trip without a display; this gate covers the
;; round trip on a live frame, through the device-dispatched
;; `font-create-name'/`font-create-object' pair:
;;
;;     xemacs -no-init-file -no-site-file -l tests/gtk-font-gui.el
;;
;; On a GTK build the selected device is a gtk device, so the round trip
;; goes through the gtk producer and the gtk consumer.  On any other
;; build the device-dispatched path belongs to another backend, so the
;; gtk producer and the gtk consumer are exercised directly instead --
;; they are pure string work and need no device.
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
   (if (eq (device-type (selected-device)) 'gtk)
       (progn
	(cnfonts-gui-check
	 '(equal "DejaVu Sans Bold 14"
		 (font-create-name (make-font :family "DejaVu Sans"
					      :weight :bold
					      :size "14pt")
				   (selected-device)))
	 "a descriptor becomes a Pango description on a live gtk device")

	(cnfonts-gui-check
	 '(let ((back (font-create-object
		       (font-create-name (make-font :family "DejaVu Sans"
						    :weight :bold
						    :size "14pt")
					 (selected-device))
		       (selected-device))))
	    (and (equal (font-family back) '("DejaVu Sans"))
		 (eq (font-weight back) :bold)
		 (equal (font-size back) "14pt")))
	 "the description parses back into the descriptor on a live gtk device")

	(cnfonts-gui-check
	 '(let ((back (font-create-object
		       (font-create-name (make-font :family "DejaVu Sans"
						    :weight :bold
						    :style font-italic-mask
						    :size "14pt")
					 (selected-device))
		       (selected-device))))
	    (and (font-italic-p back)
		 (not (font-oblique-p back))))
	 "the slant survives the round trip on a live gtk device"))
     (progn
      (princ (format
	      "NOTE: the selected device is a %s device; the device-dispatched gtk path needs a GTK build\n"
	      (device-type (selected-device))))

      (cnfonts-gui-check
       '(equal "DejaVu Sans Bold 14"
	       (gtk-font-create-name (make-font :family "DejaVu Sans"
						 :weight :bold
						 :size "14pt")))
       "the gtk producer spells a descriptor as a Pango description")

      (cnfonts-gui-check
       '(let ((back (gtk-font-create-object
		     (gtk-font-create-name (make-font :family "DejaVu Sans"
						       :weight :bold
						       :size "14pt")))))
	  (and (equal (font-family back) '("DejaVu Sans"))
	       (eq (font-weight back) :bold)
	       (equal (font-size back) "14pt")))
       "the gtk consumer parses the description back into the descriptor")))))

;;; gtk-font-gui.el ends here
