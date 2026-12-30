;;; corpus-check.el --- Re-indent Cap'n Proto files and compare -*- lexical-binding: t; -*-

;;; Commentary:

;; Indentation check of capnp2-mode against real schemas.  From the
;; repository root:
;;
;;   `emacs -Q --batch -L . -l test/corpus-check.el
;;    -f capnp2-corpus-check-batch [--offset=N] [--list-offset=N] DIR...'
;;
;; For every *.capnp file under each DIR, prints the share of non-blank
;; lines left unchanged by `indent-region', the share restored after all
;; leading whitespace is stripped, and whether a second `indent-region'
;; changes nothing; then the totals.  Leading tabs in the original are
;; expanded with `tab-width' 8 before comparing.  The exit status is 1
;; when any file signals an error or is not idempotent; the shares are
;; reported only.  --offset and --list-offset set `capnp2-indent-offset'
;; and `capnp2-indent-list-offset' (the environment variables
;; CAPNP2_INDENT_OFFSET and CAPNP2_INDENT_LIST_OFFSET do the same).

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'capnp2-mode)

(defvar capnp2-corpus-check--settings nil
  "Alist of (VARIABLE . VALUE) set in every buffer before indenting.")

(defun capnp2-corpus-check--indent (text)
  "Return TEXT after `indent-region' in `capnp2-mode'."
  (with-temp-buffer
    (insert text)
    (capnp2-mode)
    (setq-local indent-tabs-mode nil)
    (pcase-dolist (`(,var . ,val) capnp2-corpus-check--settings)
      (set (make-local-variable var) val))
    (let ((inhibit-message t))
      (indent-region (point-min) (point-max)))
    (buffer-substring-no-properties (point-min) (point-max))))

(defun capnp2-corpus-check--expand (lead)
  "Return the column reached by the whitespace string LEAD."
  (let ((col 0))
    (dolist (c (string-to-list lead) col)
      (setq col (if (eq c ?\t) (* 8 (1+ (/ col 8))) (1+ col))))))

(defun capnp2-corpus-check--reference (text)
  "Return the lines of TEXT with leading whitespace turned into spaces."
  (mapcar (lambda (l)
            (if (string-match "\\`[ \t]+" l)
                (concat (make-string (capnp2-corpus-check--expand (match-string 0 l)) ?\s)
                        (substring l (match-end 0)))
              l))
          (split-string text "\n")))

(defun capnp2-corpus-check--score (ref got)
  "Return (NON-BLANK . SAME) for the reference lines REF and the text GOT.
NON-BLANK counts the non-blank lines of REF, SAME those identical in GOT."
  (let ((got (split-string got "\n")) (n 0) (same 0))
    (dolist (r ref (cons n same))
      (let ((g (pop got)))
        (unless (string-blank-p r)
          (cl-incf n)
          (when (equal r g) (cl-incf same)))))))

(defun capnp2-corpus-check-file (file)
  "Check FILE; return (LINES UNCHANGED RESTORED IDEMPOTENT ERROR)."
  (let* ((text (with-temp-buffer
                 (insert-file-contents file)
                 (buffer-string)))
         (ref (capnp2-corpus-check--reference text)))
    (condition-case err
        (let* ((once (capnp2-corpus-check--indent text))
               (unchanged (capnp2-corpus-check--score ref once))
               (restored (capnp2-corpus-check--score
                          ref (capnp2-corpus-check--indent
                               (replace-regexp-in-string "^[ \t]+" "" text)))))
          (list (car unchanged) (cdr unchanged) (cdr restored)
                (string= once (capnp2-corpus-check--indent once)) nil))
      (error (list (car (capnp2-corpus-check--score ref "")) 0 0 nil
                   (error-message-string err))))))

(defun capnp2-corpus-check--share (part whole)
  "Return PART / WHOLE formatted with four decimals, 1 when WHOLE is 0."
  (format "%.4f" (if (zerop whole) 1.0 (/ (float part) whole))))

(defun capnp2-corpus-check--parse-args (args)
  "Set offsets from the environment and options in ARGS; return the rest."
  (let ((num (lambda (s) (if (equal s "nil") nil (string-to-number s))))
        rest)
    (dolist (spec '(("CAPNP2_INDENT_OFFSET" . capnp2-indent-offset)
                    ("CAPNP2_INDENT_LIST_OFFSET" . capnp2-indent-list-offset)))
      (when (getenv (car spec))
        (push (cons (cdr spec) (funcall num (getenv (car spec))))
              capnp2-corpus-check--settings)))
    (dolist (a args (nreverse rest))
      (cond ((string-match "\\`--offset=\\(.*\\)" a)
             (push (cons 'capnp2-indent-offset (funcall num (match-string 1 a)))
                   capnp2-corpus-check--settings))
            ((string-match "\\`--list-offset=\\(.*\\)" a)
             (push (cons 'capnp2-indent-list-offset (funcall num (match-string 1 a)))
                   capnp2-corpus-check--settings))
            (t (push a rest))))))

(defun capnp2-corpus-check-batch ()
  "Check the *.capnp files under the directories on the command line.
Print one tab-separated row per file and a total row, then exit with
status 1 if any file signalled an error or was not idempotent."
  (let ((dirs (capnp2-corpus-check--parse-args command-line-args-left))
        (lines 0) (unchanged 0) (restored 0) (files 0) (bad 0))
    (setq command-line-args-left nil)
    (princ "file\tlines\tunchanged\trestored\tidempotent\terror\n")
    (dolist (dir dirs)
      (dolist (file (directory-files-recursively dir "\\.capnp\\'"))
        (pcase-let ((`(,n ,u ,r ,idem ,err) (capnp2-corpus-check-file file)))
          (cl-incf files) (cl-incf lines n) (cl-incf unchanged u) (cl-incf restored r)
          (unless (and idem (not err)) (cl-incf bad))
          (princ (format "%s\t%d\t%s\t%s\t%s\t%s\n" (file-relative-name file) n
                         (capnp2-corpus-check--share u n) (capnp2-corpus-check--share r n)
                         (if idem "yes" "NO") (or err ""))))))
    (princ (format "TOTAL\t%d\t%s\t%s\t%d/%d\t%d failing\n" lines
                   (capnp2-corpus-check--share unchanged lines)
                   (capnp2-corpus-check--share restored lines)
                   (- files bad) files bad))
    (kill-emacs (if (zerop bad) 0 1))))

;;; corpus-check.el ends here
