;; gtk-font-menu.el --- Managing menus of GTK fonts.

;; Copyright (C) 1994 Free Software Foundation, Inc.
;; Copyright (C) 1995 Tinker Systems and INS Engineering Corp.
;; Copyright (C) 1997 Sun Microsystems

;; Author: Jamie Zawinski <jwz@jwz.org>
;; Restructured by: Jonathan Stigelman <Stig@hackvan.com>
;; Mule-ized by: Martin Buchholz
;; More restructuring for MS-Windows by Andy Piper <andy@xemacs.org>
;; GTK-ized by: William Perry <wmperry@xemacs.org>

;; This file is part of XEmacs.

;; XEmacs is free software: you can redistribute it and/or modify it
;; under the terms of the GNU General Public License as published by the
;; Free Software Foundation, either version 3 of the License, or (at your
;; option) any later version.

;; XEmacs is distributed in the hope that it will be useful, but WITHOUT
;; ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
;; FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
;; for more details.

;; You should have received a copy of the GNU General Public License
;; along with XEmacs.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; The GTK font menu is the counterpart of the Xft menu in x-font-menu.el:
;; it lists the fonts the GTK backend actually has, as Pango descriptions.
;; The query is `font-list', which for a GTK device returns genuine Pango
;; descriptions, and the parser is `gtk-font-create-object' (see font.el),
;; so no XLFD wildcard or XLFD regexp appears on this path.

;;; Code:

(require 'font-menu)
(require 'font)

(defvar gtk-fonts-menu-junk-families
  (mapconcat
   #'identity
   '("cursor" "glyph" "symbol"	; Obvious losers.
     "\\`Ax...\\'"		; FrameMaker fonts - there are just way too
				;  many of these, and there is a different
				;  font family for each font face!  Losers.
				;  "Axcor" -> "Applix Courier Roman",
				;  "Axcob" -> "Applix Courier Bold", etc.
     )
   "\\|")
  "A regexp matching font families which are uninteresting (e.g. cursor fonts).")

(defconst gtk-font-menu-sizes
  '(6 8 10 11 12 13 14 15 16 17 18 20 22 24 30 36)
  "Common font sizes, in points, offered by the GTK font menu.
GTK fonts are scalable, so the size submenu offers this fixed range rather
than the sizes a face happens to report.")

(defun gtk-font-menu-weight-word (weight)
  "Return the Pango word for the font weight keyword WEIGHT.
A descriptor with no explicit weight is the normal weight."
  (or (cdr (assq weight gtk-font-weight-mappings)) "Normal"))

;;;###autoload
(defun gtk-reset-device-font-menus (device &optional debug)
  "Generates the `Font', `Size', and `Weight' submenus for the Options menu.
This is run the first time that a font-menu is needed for each device.
If you don't like the lazy invocation of this function, you can add it to
`create-device-hook' and that will make the font menus respond more quickly
when they are selected for the first time.  If you add fonts to your system,
or if you change your font path, you can call this to re-initialize the menus."
  (let ((case-fold-search t)
        family weight entry
        dev-cache cache families weights)
    (dolist (name (cond ((null debug)	; debugging kludge
			 (font-list "*" device))
			((stringp debug) (split-string debug "\n"))
			(t debug)))
      (let* ((font (gtk-font-create-object name))
             (fam (car (font-family font))))
        (setq family fam
              weight (gtk-font-menu-weight-word (font-weight font)))
        (unless (or (null family)
                    (string-match gtk-fonts-menu-junk-families family))
          (setq entry (or (assoc family cache)
                          (car (push (list family nil gtk-font-menu-sizes)
                                     cache))))
          (or (member family families) (push family families))
          (or (member weight weights) (push weight weights))
          (or (member weight (elt entry 1)) (push weight (elt entry 1))))))
    (setq families (sort families 'string-lessp)
          weights  (sort weights 'string-lessp)
          cache    (sort cache (lambda (a b) (string-lessp (car a) (car b)))))
    (dolist (entry cache)
      (setf (elt entry 1) (sort (elt entry 1) 'string-lessp)))
    (setq dev-cache (assq device device-fonts-cache))
    (or dev-cache
	(setq dev-cache (car (push (list device) device-fonts-cache))))
    (setcdr
     dev-cache
     (vector
      cache
      (mapcar (lambda (x)
		(vector x
			(list 'font-menu-set-font x nil nil)
			:style 'radio :active nil :selected nil))
	      families)
      (mapcar (lambda (x)
		(vector (number-to-string x)
			(list 'font-menu-set-font nil nil x)
			:style 'radio :active nil :selected nil))
	      gtk-font-menu-sizes)
      (mapcar (lambda (x)
		(vector x
			(list 'font-menu-set-font nil x nil)
			:style 'radio :active nil :selected nil))
	      weights)))
    (cdr dev-cache)))

;; Extract font information from a face.  We examine the font instance name,
;; which on a GTK device is a Pango description.
;;;###autoload
(defun* gtk-font-menu-font-data (face dcache)
  (let* ((domain (if font-menu-this-frame-only-p
		     (selected-frame)
		   (selected-device)))
	 (name (font-instance-name (face-font-instance face domain)))
	 (font (gtk-font-create-object name))
	 (family (car (font-family font))))
    (if (null family)
	(make-vector 5 nil)
      (let* ((entry (assoc family (aref dcache 0)))
	     (size (font-size font)))
	(if (null entry)
	    (make-vector 5 nil)
	  (vector entry
		  family
		  (if size
		      (truncate (font-spatial-to-canonical size domain))
		    0)
		  (gtk-font-menu-weight-word (font-weight font))
		  (cond ((font-italic-p font) "Italic")
			((font-oblique-p font) "Oblique"))))))))

(defun gtk-font-menu-load-font (family weight size slant resolution)
  "Try to load a Pango font with the requested properties.
FAMILY is a family name, WEIGHT a Pango weight word, SIZE a point size and
SLANT one of \"Italic\" or \"Oblique\".  The weight and slant are only hints.
RESOLUTION is accepted so this matches the `font-menu-load-font' device
method the other backends implement; Pango ignores it."
  (let* ((weight-keyword (and weight
			      (cdr (assoc (downcase weight)
					  gtk-font-parse-weight-mappings))))
	 ;; The size must keep its unit all the way to `gtk-font-create-name':
	 ;; the font layer reads a unit-less size as pixels, so a point size
	 ;; written as a bare number came back as its pixel twin and every
	 ;; face the menu rewrote shrank.
	 (size (and size (if (numberp size)
			     (concat (int-to-string size) "pt")
			   size)))
	 (font (make-font :family family
			  :weight (and (not (eq weight-keyword :normal))
				       weight-keyword)
			  :size size)))
    (when (equal slant "Italic")
      (set-font-italic-p font t))
    (when (equal slant "Oblique")
      (set-font-oblique-p font t))
    (make-font-instance (gtk-font-create-name font (selected-device))
			(selected-device) t)))

(provide 'gtk-font-menu)

;;; gtk-font-menu.el ends here
