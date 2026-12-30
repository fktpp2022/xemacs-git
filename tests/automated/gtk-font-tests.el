;;; gtk-font-tests.el --- device-free tests for the gtk font layer   -*- coding: utf-8 -*-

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

;; The gtk half of the font layer's verification plan (ticket #267).  The
;; gtk row of `font-window-system-mappings' names the gtk producer and
;; consumer, and those two round-trip a font descriptor through a Pango
;; font description.  Both are pure string work, so this gate needs no
;; display and no live frame: `-batch' gives a `stream' device, and the
;; only device-dependent step (the device's default font descriptor) is
;; stubbed out below.

;;; Code:

(eval-when-compile
  (condition-case nil
      (require 'test-harness)
    (file-error
     (push "." load-path)
     (when (and (boundp 'load-file-name) (stringp load-file-name))
       (push (file-name-directory load-file-name) load-path))
     (require 'test-harness))))

(require 'font)

;;; The mapping table

(Assert (equal (mapcar #'car font-window-system-mappings)
               '(x gtk mswindows msprinter tty))
        "the mapping table is exactly the backends that carry fonts")

(Assert (equal (cdr-safe (assq 'x font-window-system-mappings))
               '(x-font-create-name x-font-create-object))
        "the x row still names the core-X functions")

(Assert (equal (cdr-safe (assq 'gtk font-window-system-mappings))
               '(gtk-font-create-name gtk-font-create-object))
        "the gtk row names the gtk functions")

(Assert (equal (cdr-safe (assq 'mswindows font-window-system-mappings))
               '(mswindows-font-create-name mswindows-font-create-object))
        "the mswindows row still names the mswindows functions")

(Assert (equal (cdr-safe (assq 'msprinter font-window-system-mappings))
               '(mswindows-font-create-name mswindows-font-create-object))
        "the msprinter row still names the mswindows functions")

(Assert (equal (cdr-safe (assq 'tty font-window-system-mappings))
               '(tty-font-create-plist tty-font-create-object))
        "the tty row still names the tty functions")

(dolist (row font-window-system-mappings)
  (Assert (fboundp (cadr row))
          (format "font name producer for %s is defined" (car row)))
  (Assert (fboundp (car (cdr (cdr row))))
          (format "font object producer for %s is defined" (car row))))

;;; The descriptor <-> Pango description round trip

;; The producer asks the device for its default font descriptor.  A batch
;; run has no gtk device, so that lookup is answered with an empty
;; descriptor: a device with no default font contributes nothing to a
;; description.  Everything else is pure string work.
(defmacro gtk-font-tests--with-default-object (&rest body)
  `(flet ((font-default-object-for-device (&optional _device)
             (make-font)))
     ,@body))

(gtk-font-tests--with-default-object
 (let* ((font (make-font :family "DejaVu Sans"
                         :weight :demi-bold
                         :style font-italic-mask
                         :size "14pt"))
        (name (gtk-font-create-name font))
        (back (gtk-font-create-object name)))
   (Assert (equal name "DejaVu Sans SemiBold Italic 14")
           "the producer spells the descriptor as a Pango description")
   (Assert (equal (font-family back) '("DejaVu Sans"))
           "the family survives the round trip")
   (Assert (eq (font-weight back) :demi-bold)
           "the weight survives the round trip")
   (Assert (font-italic-p back)
           "the slant survives the round trip")
   (Assert (not (font-oblique-p back))
           "no oblique is invented")
   (Assert (equal (font-size back) "14pt")
           "the size survives the round trip")))

(gtk-font-tests--with-default-object
 (let* ((font (make-font :family "Sans" :style font-bold-mask :size "14pt"))
        (name (gtk-font-create-name font))
        (back (gtk-font-create-object name)))
   (Assert (equal name "Sans Bold 14")
           "a bold style bit becomes the Pango Bold word")
   (Assert (eq (font-weight back) :bold)
           "the Bold word parses back as the bold weight")
   (Assert (font-bold-p back)
           "the bold bit is set again")))

(gtk-font-tests--with-default-object
 (let* ((font (make-font :family "Sans" :style font-oblique-mask :size "14pt"))
        (name (gtk-font-create-name font))
        (back (gtk-font-create-object name)))
   (Assert (equal name "Sans Oblique 14")
           "an oblique style bit becomes the Pango Oblique word")
   (Assert (font-oblique-p back)
           "the oblique bit survives the round trip")
   (Assert (not (font-italic-p back))
           "no italic is invented")))

(gtk-font-tests--with-default-object
 (dolist (weight '(:extra-light :light :demi-light :book :medium
                    :normal :demi-bold :bold :extra-bold))
   (let* ((font (make-font :family "Sans" :weight weight :size "14pt"))
          (back (gtk-font-create-object (gtk-font-create-name font))))
     (Assert (eq (font-weight back) weight)
             (format "the %s weight survives the round trip" weight)))))

;; Pango's vocabulary has one semi-bold, so :demi comes back as the
;; canonical :demi-bold.
(gtk-font-tests--with-default-object
 (let* ((font (make-font :family "Sans" :weight :demi :size "14pt"))
        (back (gtk-font-create-object (gtk-font-create-name font))))
   (Assert (eq (font-weight back) :demi-bold)
           ":demi canonicalizes to :demi-bold, Pango's only semi-bold")))

(gtk-font-tests--with-default-object
 (let* ((font (make-font :family "Sans" :size 12))
        (name (gtk-font-create-name font))
        (back (gtk-font-create-object name)))
   (Assert (equal name "Sans 12")
           "a numeric size is spelled in points")
   (Assert (equal (font-size back) "12pt")
           "the parsed size is a \"12pt\" descriptor size")))

(gtk-font-tests--with-default-object
 (let* ((font (make-font :family "Sans"))
        (name (gtk-font-create-name font))
        (back (gtk-font-create-object name)))
   (Assert (equal name "Sans")
           "a bare family needs no style words")
   (Assert (equal (font-family back) '("Sans"))
           "the bare family survives the round trip")
   (Assert (null (font-weight back))
           "no weight is invented")
   (Assert (null (font-size back))
           "no size is invented")))

;;; gtk-font-tests.el ends here
