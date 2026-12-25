;;; gtk-faces.el --- GTK-specific face frobnication, aka black magic.

;; Copyright (C) 1992-4, 1997 Free Software Foundation, Inc.
;; Copyright (C) 1995, 1996 Ben Wing.
;; Copyright (c) 2000 William Perry

;; Author: William M. Perry <wmperry@gnu.org>
;; Maintainer: XEmacs Development Team
;; Keywords: extensions, internal, dumped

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

;;; Synched up with: Not synched.

;;; Commentary:

;; This file is dumped with XEmacs (when GTK support is compiled in).

(globally-declare-fboundp
 (unless (valid-device-type-p 'gtk)
   '(gtk-init-pointers
     gtk-font-selection-dialog-new
     gtk-widget-set-sensitive gtk-font-selection-dialog-apply-button
     gtk-signal-connect gtk-main-quit
     gtk-font-selection-dialog-ok-button
     gtk-font-selection-dialog-get-font-name gtk-widget-destroy
     font-menu-set-font font-family font-size
     gtk-font-selection-dialog-cancel-button gtk-widget-show-all
     gtk-main gtk-style-info)))

(globally-declare-boundp
 (unless (valid-device-type-p 'gtk)
   '(gtk-major-version gtk-fallback-font-name)))

(autoload 'x-font-xlfd-font-name-p "x-faces")
(autoload 'x-font-size "x-faces")

(eval-when-compile
  (defmacro gtk-style-munge-face (face attribute value)
    (let ((func (intern (format "face-%s" (eval attribute)))))
      `(add-spec-to-specifier (,func ,face) ,value nil '(gtk default) 'prepend))))

;;; gtk-init-device-faces is responsible for initializing default
;;; values for faces on a newly created device.
;;;
(defun gtk-init-device-faces (device)
  ;;
  ;; If the "default" face didn't have a font specified, try to pick one.
  ;;
  (when (and (eq (device-type device) 'gtk)
	     (= gtk-major-version 2))
    (let* ((style (gtk-style-info device))
	   (normal 0)			; GTK_STATE_NORMAL
	   ;;(active 1)			; GTK_STATE_ACTIVE
	   (prelight 2)			; GTK_STATE_PRELIGHT
	   (selected 3)			; GTK_STATE_SELECTED
	   ;;(insensitive 4)		; GTK_STATE_INSENSITIVE
	   )
      (gtk-style-munge-face 'highlight 'foreground
			    (nth prelight (plist-get style 'text)))
      (gtk-style-munge-face 'highlight 'background
			    (nth prelight (plist-get style 'background)))
      (gtk-style-munge-face 'zmacs-region 'foreground
			    (nth selected (plist-get style 'text)))
      (gtk-style-munge-face 'zmacs-region 'background
			    (nth selected (plist-get style 'background)))
      (gtk-style-munge-face 'toolbar 'background
			    (nth normal (plist-get style 'base)))
      (gtk-style-munge-face 'toolbar 'foreground
			    (nth normal (plist-get style 'text)))
      (set-face-background 'modeline [toolbar background] '(gtk default))
      (set-face-foreground 'modeline [toolbar foreground] '(gtk default))
      )
    (gtk-init-pointers)))

;;; This is called from `init-frame-faces', which is called from
;;; init_frame_faces() which is called from Fmake_frame(), to perform
;;; any device-specific initialization.
;;;
(defun gtk-init-frame-faces (frame)
  )

(defun gtk-init-global-faces ()
  )


;;; Lots of this stolen from x-faces.el - I'm not sure if this will
;;; require a rewrite for win32 or not?
(defconst gtk-font-regexp nil)
(defconst gtk-font-regexp-head nil)
(defconst gtk-font-regexp-head-2 nil)
(defconst gtk-font-regexp-weight nil)
(defconst gtk-font-regexp-slant nil)
(defconst gtk-font-regexp-pixel nil)
(defconst gtk-font-regexp-point nil)
(defconst gtk-font-regexp-foundry-and-family nil)
(defconst gtk-font-regexp-registry-and-encoding nil)
(defconst gtk-font-regexp-spacing nil)

;;; Regexps matching font names in "Host Portable Character Representation."
;;;
(let ((- 		"[-?]")
      (foundry		"[^-]*")
      (family 		"[^-]*")
      (weight		"\\(bold\\|demibold\\|medium\\|black\\)")	; 1
;     (weight\?		"\\(\\*\\|bold\\|demibold\\|medium\\|\\)")	; 1
      (weight\?		"\\([^-]*\\)")					; 1
      (slant		"\\([ior]\\)")					; 2
;     (slant\?		"\\([ior?*]?\\)")				; 2
      (slant\?		"\\([^-]?\\)")					; 2
;     (swidth		"\\(\\*\\|normal\\|semicondensed\\|\\)")	; 3
      (swidth		"\\([^-]*\\)")					; 3
;     (adstyle		"\\(\\*\\|sans\\|\\)")				; 4
      (adstyle		"\\([^-]*\\)")					; 4
      (pixelsize	"\\(\\*\\|[0-9]+\\)")				; 5
      (pointsize	"\\(\\*\\|0\\|[0-9][0-9]+\\)")			; 6
;      (resx		"\\(\\*\\|[0-9][0-9]+\\)")			; 7
;      (resy		"\\(\\*\\|[0-9][0-9]+\\)")			; 8
      (resx		"\\([*0]\\|[0-9][0-9]+\\)")			; 7
      (resy		"\\([*0]\\|[0-9][0-9]+\\)")			; 8
      (spacing		"[cmp?*]")
      (avgwidth		"\\(\\*\\|[0-9]+\\)")				; 9
      (registry		"[^-]*") ; some fonts have omitted registries
;      (encoding	".+")		; note that encoding may contain "-"...
      (encoding	"[^-]+")		; false!
      )
  (setq gtk-font-regexp
	(concat "\\`\\*?[-?*]"
		foundry - family - weight\? - slant\? - swidth - adstyle -
		pixelsize - pointsize - resx - resy - spacing - avgwidth -
		registry - encoding "\\'"
		))
  (setq gtk-font-regexp-head
	(concat "\\`[-?*]" foundry - family - weight\? - slant\?
		"\\([-*?]\\|\\'\\)"))
  (setq gtk-font-regexp-head-2
	(concat "\\`[-?*]" foundry - family - weight\? - slant\?
		- swidth - adstyle - pixelsize - pointsize
		"\\([-*?]\\|\\'\\)"))
  (setq gtk-font-regexp-slant (concat - slant -))
  (setq gtk-font-regexp-weight (concat - weight -))
  ;; if we can't match any of the more specific regexps (unfortunate) then
  ;; look for digits; assume 2+ digits is 10ths of points, and 1-2 digits
  ;; is pixels.  Bogus as hell.
  (setq gtk-font-regexp-pixel "[-?*]\\([0-9][0-9]?\\)[-?*]")
  (setq gtk-font-regexp-point "[-?*]\\([0-9][0-9]+\\)[-?*]")
  ;; the following two are used by x-font-menu.el.
  (setq gtk-font-regexp-foundry-and-family
	(concat "\\`[-?*]" foundry - "\\(" family "\\)" -))
  (setq gtk-font-regexp-registry-and-encoding
	(concat - "\\(" registry "\\)" - "\\(" encoding "\\)\\'"))
  (setq gtk-font-regexp-spacing
	(concat - "\\(" spacing "\\)" - avgwidth
		- registry - encoding "\\'"))
  )

(defconst gtk-font-weights
  '(("thin")
    ("ultralight")
    ("light" . "light")
    ("book")
    ("normal")
    ("medium" . "medium")
    ("semibold" . "demibold")
    ("bold" . "bold")
    ("ultrabold")
    ("heavy" . "black")
    ("ultraheavy"))
  "list of gtk font weight names and XLFD equivalents.")

(defconst gtk-font-slants
  '("Normal" "Italic" "Oblique")
  "List of Gtk slant names")

;; (defvaralias 'x-font-regexp 'gtk-font-regexp)
;; (defvaralias 'x-font-regexp-head 'gtk-font-regexp-head)
;; (defvaralias 'x-font-regexp-head-2 'gtk-font-regexp-head-2)
;; (defvaralias 'x-font-regexp-weight 'gtk-font-regexp-weight)
;; (defvaralias 'x-font-regexp-slant 'gtk-font-regexp-slant)
;; (defvaralias 'x-font-regexp-pixel 'gtk-font-regexp-pixel)
;; (defvaralias 'x-font-regexp-point 'gtk-font-regexp-point)
;; (defvaralias 'x-font-regexp-foundry-and-family 'gtk-font-regexp-foundry-and-family)
;; (defvaralias 'x-font-regexp-registry-and-encoding 'gtk-font-regexp-registry-and-encoding)
;; (defvaralias 'x-font-regexp-spacing 'gtk-font-regexp-spacing)


(defun gtk-convert-font-from-xlfd (font)
  (if (not (x-font-xlfd-font-name-p font))
      font
    (let (family
          (weight (match-string 1 font))
          (slant (match-string 2 font))
          (size (x-font-size font)))
      (defvar x-font-regexp-foundry-and-family)
      (if (string-match x-font-regexp-foundry-and-family font)
          (setq family (capitalize (match-string 1 font)))
        (setq family gtk-fallback-font-name))
      (concat family " "
              (gtk-convert-font-weight-from-xlfd weight) " "
              (gtk-convert-font-slant-from-xlfd slant) " "
              (number-to-string
               (gtk-convert-font-size-from-xlfd size))))))

(defun gtk-convert-font-weight-from-xlfd (xlfd-weight)
  (if (null xlfd-weight)
      ""
    (let* ((weight (downcase xlfd-weight))
           (equiv (rassoc weight gtk-font-weights)))
      (if (null equiv)
          ""
        (capitalize (car equiv))))))

(defun gtk-convert-font-slant-from-xlfd (xlfd-slant)
  (if (null xlfd-slant)
      ""
    (let ((slant (downcase xlfd-slant)))
      (cond
       ((equal slant "r") "Normal")
       ((equal slant "i") "Italic")
       ((equal slant "o") "Oblique")
       (t "")))))

(defun gtk-convert-font-size-from-xlfd (size)
  ;; More than 80 point can't be displayed!
  (if (>= size 80 )
      (/ size 10)
    size))


;;; The frobbers work on Pango font descriptions, not XLFD fields: they
;;; spell the family, weight, slant and size the way Pango writes them
;;; (see `gtk-font-create-name' in font.el).  These Lisp definitions
;;; intentionally override the C primitives of the same name in
;;; src/fontcolor-gtk.c: those set a fixed weight or slant on the parsed
;;; description and always return a string, so they never move on to the
;;; next candidate when the first one is rejected.
(defun gtk-frob-font-weight (font which &optional device)
  "Return FONT, a Pango font description, with the weight word WHICH.
WHICH is one of the weight words of `gtk-font-weight-mappings', for
example \"Bold\" or \"SemiBold\".  The family, the slant and the size
are kept."
  (require 'font)
  (if (font-instance-p font) (setq font (font-instance-name font)))
  (if (null font)
      nil
    (let ((object (gtk-font-create-object font)))
      (set-font-weight object
		       (cdr-safe (assoc (downcase which)
					gtk-font-parse-weight-mappings)))
      (set-font-bold-p object (eq (font-weight object) :bold))
      (gtk-font-create-name object device))))

(defun gtk-frob-font-slant (font which &optional device)
  "Return FONT, a Pango font description, with the slant word WHICH.
WHICH is a Pango style word: \"Italic\" or \"Oblique\", or \"Upright\"
for a description that spells no slant at all."
  (require 'font)
  (if (font-instance-p font) (setq font (font-instance-name font)))
  (if (null font)
      nil
    (let ((word (downcase which))
	  (object (gtk-font-create-object font)))
      (set-font-italic-p object (string= word "italic"))
      (set-font-oblique-p object (string= word "oblique"))
      (gtk-font-create-name object device))))

(defun gtk-make-font-bold (font &optional device)
  "Given a Pango font description, attempt to make a `bold' font.
If it fails, return nil."
  (or (try-font-name (gtk-frob-font-weight font "Bold" device) device)
      (try-font-name (gtk-frob-font-weight font "UltraBold" device) device)
      (try-font-name (gtk-frob-font-weight font "SemiBold" device) device)))

(defun gtk-make-font-unbold (font &optional device)
  "Given a Pango font description, attempt to make a non-bold font.
If it fails, return nil."
  (try-font-name (gtk-frob-font-weight font "Medium" device) device))

(defcustom try-oblique-before-italic-fonts t
  "*If nil, italic fonts are searched before oblique fonts.
If non-nil, oblique fonts are tried before italic fonts.  This is mostly
applicable to adobe-courier fonts"
  :type 'boolean
  :tag "Try Oblique Before Italic Fonts"
  :group 'x)
(define-obsolete-variable-alias '*try-oblique-before-italic-fonts*
  'try-oblique-before-italic-fonts)

(defun gtk-make-font-italic (font &optional device)
  "Given a Pango font description, attempt to make an `italic' font.
If it fails, return nil."
  (if try-oblique-before-italic-fonts
      (or (try-font-name (gtk-frob-font-slant font "Oblique" device) device)
	  (try-font-name (gtk-frob-font-slant font "Italic" device) device))
    (or (try-font-name (gtk-frob-font-slant font "Italic" device) device)
	(try-font-name (gtk-frob-font-slant font "Oblique" device) device))))

(defun gtk-make-font-unitalic (font &optional device)
  "Given a Pango font description, attempt to make a non-italic font.
If it fails, return nil."
  (try-font-name (gtk-frob-font-slant font "Upright" device) device))

(defun gtk-make-font-bold-italic (font &optional device)
  "Given a Pango font description, attempt to make a `bold-italic' font.
If it fails, return nil."
  (let ((bold (gtk-make-font-bold font device)))
    (and bold (gtk-make-font-italic bold device))))

(defun gtk-choose-font ()
  (interactive)
  (require 'gtk-font-menu)
  (require 'font)
  (let ((locale (if font-menu-this-frame-only-p
		    (selected-frame)
		  nil))
	(dialog nil))
    (setq dialog (gtk-font-selection-dialog-new "Choose default font..."))
    (put dialog 'modal t)
    (put dialog 'type 'dialog)

    (gtk-widget-set-sensitive (gtk-font-selection-dialog-apply-button dialog) nil)
    (gtk-signal-connect dialog 'destroy (lambda (&rest ignored) (gtk-main-quit)))
    (gtk-signal-connect (gtk-font-selection-dialog-ok-button dialog)
			'clicked
			(lambda (button data)
			  (let* ((dialog (car data))
				 (font (font-create-object
					(gtk-font-selection-dialog-get-font-name dialog))))
			    (gtk-widget-destroy dialog)
			    (font-menu-set-font (car (font-family font)) nil (* 10 (font-size font)))))
			(cons dialog locale))
    (gtk-signal-connect (gtk-font-selection-dialog-cancel-button dialog)
			'clicked
			(lambda (button dialog)
			  (gtk-widget-destroy dialog)) dialog)

    (gtk-widget-show-all dialog)
    (gtk-main)))
;;; gtk-faces.el ends here
