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


;;; The frobbers work on Pango font descriptions, not XLFD fields: they
;;; spell the family, weight, slant and size the way Pango writes them
;;; (see `gtk-font-create-name' in font.el).  These are the only
;;; definitions of the frobbers: the C primitives of the same name in
;;; src/fontcolor-gtk.c are gone, because they set a fixed weight or
;;; slant on the parsed description and always returned a string, so
;;; they never moved on to the next candidate when the first one was
;;; rejected.  A copy nobody can reach is worse than no copy at all.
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
