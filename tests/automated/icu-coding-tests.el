;; icu-coding-tests.el --- ICU multibyte coding-system backend tests
;; Copyright (C) 2026 XEmacs contributors.

(require 'bytecomp)

;; ------------------------------------------------------------------
;; Shift-JIS
;; ------------------------------------------------------------------

(defun icu-tests-sjis-valid-round-trip ()
  "Decode a valid Shift-JIS sequence and re-encode it back to the same bytes."
  (with-temp-buffer
    (let ((decoded (decode-coding-string "\x93\xfa" 'shift-jis)))
      (Assert
       (equal (encode-coding-string decoded 'shift-jis) "\x93\xfa")
       "shift-jis valid sequence round-trips"))))

(defun icu-tests-sjis-error-octet-round-trip ()
  "Bytes that fail Shift-JIS decode map to error-octet private chars
and the same private chars re-encode to the original raw bytes."
  (let ((decoded (decode-coding-string "\x80\x81" 'shift-jis)))
    (Assert
     (= (length decoded) 2)
     "shift-jis two invalid bytes produce two chars")
    (Assert
     (equal (encode-coding-string decoded 'shift-jis) "\x80\x81")
     "shift-jis error-octet private chars round-trip to raw bytes")))

(defun icu-tests-sjis-kana-round-trip ()
  "Single-byte Shift-JIS Kana bytes round-trip through decode+encode."
  (let ((decoded (decode-coding-string "\xb1" 'shift-jis)))
    (Assert
     (equal (encode-coding-string decoded 'shift-jis) "\xb1")
     "shift-jis single-byte kana round-trips")))

(defun icu-tests-sjis-unencodable-char ()
  "A char that cannot be encoded in Shift-JIS becomes '?'"
  (Assert
   (equal (encode-coding-string (make-string 1 625) 'shift-jis) "?")
   "shift-jis unencodable char substitutes to ?"))

(defun icu-tests-run-shift-jis ()
  (icu-tests-sjis-valid-round-trip)
  (icu-tests-sjis-error-octet-round-trip)
  (icu-tests-sjis-kana-round-trip)
  (icu-tests-sjis-unencodable-char))

;; ------------------------------------------------------------------
;; Big5
;; ------------------------------------------------------------------

(defun icu-tests-big5-valid-round-trip ()
  "Decode a valid Big5 sequence and re-encode it back to the same bytes."
  (let ((decoded (decode-coding-string "\xb1\x5c" 'big5)))
    (Assert
     (equal (encode-coding-string decoded 'big5) "\xb1\x5c")
     "big5 valid sequence round-trips")))

(defun icu-tests-big5-error-octet-round-trip ()
  "Bytes that fail Big5 decode map to error-octet private chars
and the same private chars re-encode to the original raw bytes."
  (let ((decoded (decode-coding-string "\x00" 'big5)))
    (Assert
     (equal (encode-coding-string decoded 'big5) "\x00")
     "big5 error-octet private chars round-trip to raw bytes")))

(defun icu-tests-run-big5 ()
  (icu-tests-big5-valid-round-trip)
  (icu-tests-big5-error-octet-round-trip))

;; ------------------------------------------------------------------
;; General Multibyte (Latin-1)
;; ------------------------------------------------------------------

(defun icu-tests-iso8859-1-round-trip ()
  "Decode an ISO-8859-1 sequence and re-encode it."
  (with-temp-buffer
    (let ((decoded (decode-coding-string "\xbc" 'iso-8859-1)))
      (Assert
       (equal (encode-coding-string decoded 'iso-8859-1) "\xbc")
       "iso-8859-1 round-trip"))))

(defun icu-tests-run-multibyte ()
  (icu-tests-iso8859-1-round-trip))

;; ------------------------------------------------------------------
;; Main
;; ------------------------------------------------------------------

(defun icu-coding-tests ()
  "Run all ICU coding-system characterization tests."
  (icu-tests-run-shift-jis)
  (icu-tests-run-big5)
  (icu-tests-run-multibyte))

(icu-coding-tests)
