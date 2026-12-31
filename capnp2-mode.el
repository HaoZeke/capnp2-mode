;;; capnp2-mode.el --- Major mode for Cap'n Proto schema files -*- lexical-binding: t; -*-

;; Copyright (C) 2024-2026 Rohit Goswami (HaoZeke)

;; Author: Rohit Goswami (HaoZeke) <rgoswami[at]inventati[dot]org>
;; Maintainer: Rohit Goswami (HaoZeke) <rgoswami[at]inventati[dot]org>
;; Created: October 08, 2024
;; Version: 0.1.0
;; Keywords: languages
;; Homepage: https://github.com/HaoZeke/capnp2-mode
;; Package-Requires: ((emacs "28.1"))
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; A major mode for Cap'n Proto schema files (.capnp), derived from
;; `prog-mode'.  It follows the lexer and parser of Cap'n Proto 1.4.0.
;;
;; - Syntax: `#' comments, double-quoted, backtick and hex binary
;;   strings.  An unterminated string ends at the end of its line.
;; - Font lock: keywords where the grammar uses them, declared names,
;;   fields, methods, parameters, enumerants, type references, generic
;;   parameters, built-in types, ordinals, ids, annotations and numbers.
;; - Indentation in the style of the Cap'n Proto schemas, see
;;   `capnp2-indent-offset' and `capnp2-indent-list-offset'.
;; - imenu, which-function and defun motion over declarations.
;; - xref and completion at point for declared names, through imports
;;   and `using' aliases; absolute imports are found on
;;   `capnp2-import-path'.
;; - With the capnp tool installed: a Flymake backend and
;;   `capnp2-compile'.  `capnp2-insert-file-id' and
;;   `capnp2-insert-next-ordinal' work without it.
;;
;; Visiting a .capnp or .capnp2 file selects the mode.  The
;; capnp-mode package also claims .capnp; with both installed, the
;; package loaded last wins.  To choose this mode in any case, add
;; ("\\.capnp\\'" . capnp2-mode) to `auto-mode-alist' after both load.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'xref)
(require 'compile)

(defgroup capnp2 nil
  "Major mode for Cap'n Proto schema files."
  :group 'languages
  :prefix "capnp2-"
  :link '(url-link "https://github.com/HaoZeke/capnp2-mode"))

;;;; Syntax

(defvar capnp2-mode-syntax-table
  (let ((table (make-syntax-table)))
    (dolist (c (string-to-list "!$%&*+-./:<=>?@^|~'`,;"))
      (modify-syntax-entry c "." table))
    (modify-syntax-entry ?_ "_" table)
    (modify-syntax-entry ?\" "\"" table)
    (modify-syntax-entry ?\\ "\\" table)
    (modify-syntax-entry ?# "<" table)
    (modify-syntax-entry ?\n ">" table)
    table)
  "Syntax table for `capnp2-mode'.
Backtick line strings and unterminated double-quoted strings are
handled by `capnp2--syntax-propertize'.")

(defun capnp2--fence (pos)
  "Make the character at POS a generic string fence, if there is one."
  (when (< pos (point-max))
    (put-text-property pos (1+ pos) 'syntax-table (string-to-syntax "|"))))

(defun capnp2--close-line-string ()
  "End the string at point, which is at the end of a line.
A backslash before the newline must not escape it."
  (when (eq (char-before) ?\\)
    (put-text-property (1- (point)) (point) 'syntax-table
                       (string-to-syntax ".")))
  (capnp2--fence (point)))

(defun capnp2--propertize-quote (q)
  "Close the string opened by the double quote at Q at the end of its line.
Strings cannot span lines, except hex binary literals 0x\"...\" whose
bytes may be separated by any whitespace."
  (goto-char (1+ q))
  (unless (and (>= (- q 2) (point-min))
               (string= (buffer-substring-no-properties (- q 2) q) "0x")
               (or (= (- q 2) (point-min))
                   (not (string-match-p "[A-Za-z0-9_]"
                                        (buffer-substring-no-properties (- q 3) (- q 2)))))
               (progn (skip-chars-forward "[:xdigit:] \t\n\r\f\v")
                      (eq (char-after) ?\")))
    (goto-char (1+ q))
    (while (progn (skip-chars-forward "^\"\\\\\n")
                  (and (eq (char-after) ?\\)
                       (not (memq (char-after (1+ (point))) '(?\n nil)))))
      (forward-char 2))
    (unless (eq (char-after) ?\")
      (capnp2--fence q)
      (end-of-line)
      (capnp2--close-line-string)))
  (unless (eobp) (forward-char)))

(defun capnp2--extend-syntax-propertize (start end)
  "Extend START..END across enclosing multi-line 0x\"...\" hex literals.
Uses character scanning only so `syntax-ppss' is never re-entered."
  (let ((new-start start)
        (new-end end))
    (save-excursion
      (goto-char start)
      (skip-chars-backward "[:xdigit:] \t\n\r\f\v")
      (when (and (>= (- (point) 3) (point-min))
                 (string= (buffer-substring-no-properties (- (point) 3) (point)) "0x\""))
        (setq new-start (min new-start (line-beginning-position))))
      (goto-char end)
      (skip-chars-forward "[:xdigit:] \t\n\r\f\v")
      (when (eq (char-after) ?\")
        (forward-char)
        (setq new-end (max new-end (line-end-position)))))
    (when (or (< new-start start) (> new-end end))
      (cons new-start new-end))))

(defun capnp2--syntax-propertize (start end)
  "Apply syntax properties between START and END.
A backtick starts a string that runs to the end of its line, and an
unterminated double quote ends at the end of its line, as in the
Cap'n Proto lexer."
  (goto-char start)
  (while (and (< (point) end) (re-search-forward "[\"`]" end t))
    (let ((q (match-beginning 0)))
      (unless (nth 8 (save-excursion (syntax-ppss q)))
        (if (eq (char-after q) ?\")
            (capnp2--propertize-quote q)
          (capnp2--fence q)
          (end-of-line)
          (capnp2--close-line-string))))))

;;;; Font lock

(defun capnp2--face (&rest faces)
  "Return the first defined face in FACES, for Emacs 28 fallbacks."
  (or (seq-find #'facep faces) 'default))

(defface capnp2-keyword-face
  '((t :inherit font-lock-keyword-face))
  "Face for Cap'n Proto keywords."
  :group 'capnp2)
(defface capnp2-type-definition-face
  '((t :inherit font-lock-type-face))
  "Face for names declared by struct, enum and interface."
  :group 'capnp2)
(defface capnp2-type-face
  '((t :inherit font-lock-type-face))
  "Face for type references."
  :group 'capnp2)
(defface capnp2-builtin-type-face
  '((t :inherit font-lock-builtin-face))
  "Face for built-in types such as UInt32, Text and AnyList."
  :group 'capnp2)
(defface capnp2-generic-parameter-face
  '((t :inherit font-lock-type-face))
  "Face for declared generic parameters."
  :group 'capnp2)
(defface capnp2-annotation-face
  '((t :inherit font-lock-preprocessor-face))
  "Face for annotation declarations and applications."
  :group 'capnp2)
(defface capnp2-annotation-target-face
  '((t :inherit font-lock-builtin-face))
  "Face for annotation targets such as struct, field and *."
  :group 'capnp2)
(defface capnp2-field-face
  `((t :inherit ,(capnp2--face 'font-lock-property-name-face
                                'font-lock-variable-name-face)))
  "Face for field, union and group names, and named values in tuples."
  :group 'capnp2)
(defface capnp2-method-face
  '((t :inherit font-lock-function-name-face))
  "Face for method names."
  :group 'capnp2)
(defface capnp2-parameter-face
  '((t :inherit font-lock-variable-name-face))
  "Face for method parameter names."
  :group 'capnp2)
(defface capnp2-enumerant-face
  '((t :inherit font-lock-constant-face))
  "Face for enumerant names."
  :group 'capnp2)
(defface capnp2-constant-face
  '((t :inherit font-lock-constant-face))
  "Face for names declared by const."
  :group 'capnp2)
(defface capnp2-alias-face
  '((t :inherit font-lock-type-face))
  "Face for names declared by using."
  :group 'capnp2)
(defface capnp2-ordinal-face
  `((t :inherit ,(capnp2--face 'font-lock-number-face
                                'font-lock-constant-face)))
  "Face for ordinals such as @3."
  :group 'capnp2)
(defface capnp2-id-face
  '((t :inherit font-lock-constant-face))
  "Face for file and declaration ids such as @0xa1b2c3d4e5f60718."
  :group 'capnp2)
(defface capnp2-number-face
  `((t :inherit ,(capnp2--face 'font-lock-number-face
                                'font-lock-constant-face)))
  "Face for numeric literals."
  :group 'capnp2)
(defface capnp2-literal-face
  '((t :inherit font-lock-constant-face))
  "Face for true, false, inf, nan and void."
  :group 'capnp2)
(defface capnp2-operator-face
  `((t :inherit ,(capnp2--face 'font-lock-operator-face
                                'font-lock-keyword-face)))
  "Face for the -> operator."
  :group 'capnp2)

(defconst capnp2--ident-re "[A-Za-z_][A-Za-z0-9_]*"
  "Regexp matching an identifier.")

(defconst capnp2--op-re "[!$%&*+./:<=>?@^|~-]+"
  "Regexp matching an operator token, which the lexer reads greedily.")

(defconst capnp2--number-re
  "\\_<\\(?:0x[[:xdigit:]]+\\|[0-9]+\\(?:\\.[0-9]*\\)?\\(?:[eE][-+]?[0-9]*\\)?\\)"
  "Regexp matching an integer or float literal.")

(defconst capnp2--builtin-types
  '("AnyList" "AnyPointer" "AnyStruct" "Bool" "Capability" "Data" "Float32"
    "Float64" "Int16" "Int32" "Int64" "Int8" "List" "Text" "UInt16" "UInt32"
    "UInt64" "UInt8" "Void")
  "Built-in type names.")

(defvar capnp2--spans nil
  "Pending (BEG END FACE) spans of the statement being fontified.")
(defvar capnp2--span-face nil
  "Face of the span last returned by `capnp2--match-span'.")
(defvar capnp2--statement-end nil
  "End of the statement being fontified.")
(defvar capnp2--broken nil
  "Non-nil once the current statement hit an unterminated string.")

(defun capnp2--put (beg end face)
  "Queue FACE for BEG..END."
  (push (list beg end face) capnp2--spans))

(defun capnp2--looking-at (regexp)
  "Skip whitespace and comments, then `looking-at' REGEXP."
  (forward-comment (buffer-size))
  (looking-at regexp))

(defun capnp2--token (regexp &optional face text)
  "Consume a token matching REGEXP, and equal to TEXT if non-nil.
Queue FACE for it and return its text, or nil if there is none."
  (when (and (capnp2--looking-at regexp)
             (or (null text) (equal (match-string 0) text)))
    (when face (capnp2--put (point) (match-end 0) face))
    (goto-char (match-end 0))
    (match-string-no-properties 0)))

(defun capnp2--name (&optional face)
  "Consume an identifier with FACE."
  (capnp2--token capnp2--ident-re face))

(defun capnp2--keyword (word &optional face)
  "Consume the identifier WORD as a keyword, or with FACE."
  (capnp2--token capnp2--ident-re (or face 'capnp2-keyword-face) word))

(defun capnp2--op (op &optional face)
  "Consume the operator OP with FACE."
  (capnp2--token capnp2--op-re face op))

(defun capnp2--at (char)
  "Return non-nil if CHAR begins the next token."
  (capnp2--looking-at "")
  (eq (char-after) char))

(defun capnp2--name-then (op)
  "Return non-nil if an identifier followed by operator OP is next."
  (save-excursion (and (capnp2--name) (capnp2--op op))))

(defun capnp2--skip-token ()
  "Move over one token without fontifying it."
  (cond ((or (capnp2--looking-at capnp2--ident-re) (looking-at capnp2--op-re)
             (looking-at capnp2--number-re))
         (goto-char (max (match-end 0) (1+ (point)))))
        ((memq (syntax-class (syntax-after (point))) '(7 15))
         (when (and (eq (char-after) ?\")
                    (eq (syntax-class (syntax-after (point))) 15))
           (setq capnp2--broken t))
         (goto-char (or (condition-case nil (scan-sexps (point) 1)
                            (scan-error nil))
                          (point-max))))
        ((not (eobp)) (forward-char))))

(defun capnp2--end-p ()
  "Return non-nil at the end of the current statement.
Skip whitespace and comments first.  An unterminated string ends the
statement so that it cannot swallow the following lines."
  (or capnp2--broken
      (memq (and (capnp2--looking-at "") (char-after)) '(nil ?\; ?\{ ?\}))))

(defun capnp2--list (close fn)
  "Parse a list from the opener at point to CLOSE, calling FN per element.
Stop early at a statement terminator so broken code stays local."
  (forward-char)
  (let (done)
    (while (not done)
      (let ((c (and (capnp2--looking-at "") (char-after)))
            (p (point)))
        (cond ((eq c close) (forward-char) (setq done t))
              ((capnp2--end-p) (setq done t))
              ((eq c ?,) (forward-char))
              (t (funcall fn) (when (= p (point)) (capnp2--skip-token))))))))

(defun capnp2--id (face)
  "Consume an @-prefixed integer such as an ordinal or id with FACE."
  (when (capnp2--op "@" face)
    (capnp2--token "0x[[:xdigit:]]+\\|[0-9]+" face)))

(defun capnp2--annotations ()
  "Consume annotation applications such as $Cxx.namespace(\"x\").
A parenthesized list followed by a dot holds brand arguments, as in
$Foo(Text).bar; otherwise it is the annotation value."
  (while (capnp2--op "$" 'capnp2-annotation-face)
    (when (save-excursion
            (and (capnp2--token capnp2--ident-re nil "import")
                 (capnp2--looking-at "")
                 (memq (syntax-class (syntax-after (point))) '(7 15))))
      (capnp2--keyword "import")
      (capnp2--skip-token))
    (let ((more t))
      (while more
        (let ((p (point)))
          (capnp2--op "." 'capnp2-annotation-face)
          (capnp2--name 'capnp2-annotation-face)
          (setq more
                (cond ((capnp2--at ?.) (/= p (point)))
                      ((capnp2--at ?\()
                       (let ((brand (save-excursion
                                      (condition-case nil (forward-list)
                                        (scan-error nil))
                                      (capnp2--at ?.))))
                         (capnp2--tuple brand)
                         brand)))))))))

(defun capnp2--ref (type)
  "Consume an identifier in a TYPE or, if TYPE is nil, value expression."
  (when (capnp2--looking-at capnp2--ident-re)
    (let ((word (match-string 0)))
      (capnp2--name
       (cond ((not type)
              (and (member word '("true" "false" "inf" "nan" "void"))
                   'capnp2-literal-face))
             ((member word capnp2--builtin-types) 'capnp2-builtin-type-face)
             (t 'capnp2-type-face))))))

(defun capnp2--tuple (type)
  "Consume a parenthesized list of TYPE or value expressions."
  (capnp2--list ?\) (lambda ()
                      (when (capnp2--name-then "=")
                        (capnp2--name 'capnp2-field-face)
                        (capnp2--op "="))
                      (capnp2--expr type))))

(defun capnp2--expr (type)
  "Consume an expression; TYPE non-nil means it is in type position."
  (cond ((capnp2--looking-at "0x\"")
         (capnp2--put (point) (+ 2 (point)) 'capnp2-number-face)
         (forward-char 2)
         (capnp2--skip-token))
        ((looking-at capnp2--number-re) (goto-char (match-end 0)))
        ((capnp2--op "-") (or (capnp2--token capnp2--number-re)
                              (capnp2--keyword "inf" 'capnp2-literal-face)))
        ((memq (syntax-class (syntax-after (point))) '(7 15))
         (while (memq (syntax-class (syntax-after (point))) '(7 15))
           (capnp2--skip-token)
           (capnp2--looking-at "")))
        ((eq (char-after) ?\[)
         (capnp2--list ?\] (lambda () (capnp2--expr type))))
        ((eq (char-after) ?\() (capnp2--tuple type))
        ((and (save-excursion
                (and (or (capnp2--token capnp2--ident-re nil "import")
                         (capnp2--token capnp2--ident-re nil "embed"))
                     (capnp2--looking-at "")
                     (memq (syntax-class (syntax-after (point))) '(7 15))))
              (or (capnp2--keyword "import") (capnp2--keyword "embed")))
         (capnp2--skip-token))
        ((capnp2--op ".") (capnp2--ref type))
        (t (capnp2--ref type)))
  (while (cond ((capnp2--op ".") (capnp2--ref type) t)
               ((capnp2--at ?\() (capnp2--tuple type) t))))

(defun capnp2--params ()
  "Consume a method parameter or result list."
  (cond ((capnp2--at ?\()
         (capnp2--list ?\) (lambda ()
                             (if (not (capnp2--name-then ":"))
                                 (capnp2--expr t)
                               (capnp2--name 'capnp2-parameter-face)
                               (capnp2--op ":")
                               (capnp2--expr t)
                               (when (capnp2--op "=") (capnp2--expr nil))
                               (capnp2--annotations)))))
        ((capnp2--keyword "stream"))
        (t (capnp2--expr t))))

(defun capnp2--generic-parameters (close)
  "Consume declared generic parameters if the next token is an opener.
CLOSE is the expected closing character."
  (when (capnp2--at (if (eq close ?\]) ?\[ ?\())
    (capnp2--list close
                  (lambda () (capnp2--name 'capnp2-generic-parameter-face)))))

(defun capnp2--member ()
  "Consume a field, union, group, method or enumerant declaration."
  (let ((name (point))
        (name-end (progn (capnp2--name) (point))))
    (let ((ordinal (capnp2--id 'capnp2-ordinal-face)))
      (capnp2--op "!" 'capnp2-ordinal-face)
      (cond ((capnp2--op ":")
             (capnp2--put name name-end 'capnp2-field-face)
             (unless (or (capnp2--keyword "union") (capnp2--keyword "group"))
               (capnp2--expr t)
               (when (capnp2--op "=") (capnp2--expr nil))))
            ((and ordinal (not (capnp2--looking-at "[;$}]\\|\\'")))
             (capnp2--put name name-end 'capnp2-method-face)
             (capnp2--generic-parameters ?\])
             (capnp2--params)
             (when (capnp2--op "->" 'capnp2-operator-face)
               (capnp2--params)))
            (ordinal
             (capnp2--put name name-end 'capnp2-enumerant-face))))
    (capnp2--annotations)))

(defun capnp2--declaration ()
  "Classify the statement at point by its leading tokens and fontify it."
  (let ((word (and (looking-at capnp2--ident-re) (match-string 0))))
    (cond
     ((not word)
      (or (capnp2--id 'capnp2-id-face) (capnp2--annotations)))
     ((save-excursion (capnp2--name) (capnp2--looking-at "[@:]"))
      (capnp2--member))
     ((member word '("struct" "interface" "enum"))
      (capnp2--keyword word)
      (capnp2--name 'capnp2-type-definition-face)
      (capnp2--id 'capnp2-id-face)
      (capnp2--generic-parameters ?\))
      (when (capnp2--keyword "extends")
        (when (capnp2--at ?\() (capnp2--tuple t)))
      (capnp2--annotations))
     ((equal word "annotation")
      (capnp2--keyword word)
      (capnp2--name 'capnp2-annotation-face)
      (capnp2--id 'capnp2-id-face)
      (when (capnp2--at ?\()
        (capnp2--list ?\) (lambda ()
                            (or (capnp2--name 'capnp2-annotation-target-face)
                                (capnp2--op "*" 'capnp2-annotation-target-face)))))
      (when (capnp2--op ":") (capnp2--expr t))
      (capnp2--annotations))
     ((equal word "const")
      (capnp2--keyword word)
      (capnp2--name 'capnp2-constant-face)
      (capnp2--id 'capnp2-id-face)
      (when (capnp2--op ":") (capnp2--expr t))
      (when (capnp2--op "=") (capnp2--expr nil))
      (capnp2--annotations))
     ((equal word "using")
      (capnp2--keyword word)
      (when (capnp2--name-then "=")
        (capnp2--name 'capnp2-alias-face)
        (capnp2--op "="))
      (capnp2--expr t))
     ((equal word "union")
      (capnp2--keyword word)
      (capnp2--annotations)))))

(defun capnp2--parse-statement ()
  "Queue faces for the statement matched by `capnp2--match-statement'.
Return the end of the statement."
  (setq capnp2--spans nil
        capnp2--broken nil)
  (save-excursion
    (goto-char (match-beginning 0))
    (let ((case-fold-search nil))
      (capnp2--declaration)
      (while (not (capnp2--end-p))
        (capnp2--skip-token))
      (unless (or capnp2--broken (eobp)) (forward-char))
      (setq capnp2--spans (nreverse capnp2--spans))
      (setq capnp2--statement-end (point)))))

(defun capnp2--match-statement (limit)
  "Match the first character of the next statement starting before LIMIT."
  (forward-comment (buffer-size))
  (while (memq (char-after) '(?\; ?\{ ?\}))
    (forward-char)
    (forward-comment (buffer-size)))
  (when (and (< (point) limit) (not (eobp)))
    (set-match-data (list (point) (1+ (point))))
    (forward-char)
    t))

(defun capnp2--match-span (_limit)
  "Match the next queued span of the current statement."
  (when-let* ((span (pop capnp2--spans)))
    (set-match-data (list (nth 0 span) (nth 1 span)))
    (setq capnp2--span-face (nth 2 span))
    (goto-char (nth 1 span))))

(defun capnp2--statement-bound (pos forward)
  "Return the start of the statement around POS, or its end if FORWARD.
Statements end at ; { or } outside strings and comments."
  (save-excursion
    (goto-char pos)
    (let (found)
      (while (and (not found)
                  (if forward (re-search-forward "[;{}]" nil t)
                    (re-search-backward "[;{}]" nil t)))
        (let* ((term (if forward (1- (point)) (point)))
               (ppss (save-excursion (syntax-ppss term)))
               (start (nth 8 ppss)))
          (cond
           ((not start) (setq found t))
           ((not forward) (goto-char start))
           ((nth 4 ppss) (end-of-line))
           (t (goto-char start)
              (condition-case nil (forward-sexp 1)
                (scan-error (goto-char (point-max))))
              (when (< (point) (1+ term))
                (goto-char (1+ term)))))))
      (cond (forward (if found (point) (point-max)))
            (t (if found (forward-char) (goto-char (point-min)))
               (forward-comment (buffer-size))
               (min pos (point)))))))

(defvar font-lock-beg)
(defvar font-lock-end)

(defun capnp2--extend-region ()
  "Extend the font lock region to whole statements."
  (let ((beg (capnp2--statement-bound font-lock-beg nil))
        (end (capnp2--statement-bound font-lock-end t)))
    (when (or (< beg font-lock-beg) (> end font-lock-end))
      (setq font-lock-beg (min beg font-lock-beg)
            font-lock-end (max end font-lock-end)))))

(defvar capnp2-font-lock-keywords
  `((capnp2--match-statement
     (capnp2--match-span (capnp2--parse-statement)
                         (goto-char capnp2--statement-end)
                         (0 capnp2--span-face)))
    (,capnp2--number-re . 'capnp2-number-face))
  "Font lock keywords for `capnp2-mode'.
Each statement is classified by its leading tokens, which decide the
faces of its names, types, ordinals and annotations.")

;;;; Indentation

(defcustom capnp2-indent-offset 2
  "Number of columns for one level of indentation in `capnp2-mode'."
  :type 'integer
  :safe #'integerp
  :group 'capnp2)

(defun capnp2--list-offset-p (value)
  "Return non-nil if VALUE is nil or an integer."
  (or (null value) (integerp value)))

(defcustom capnp2-indent-list-offset nil
  "Columns to indent list contents when the opening paren ends its line.
This applies to struct and list values, and to parameter lists, whose
opening `(' or `[' is the last token on its line.  The default nil
means twice `capnp2-indent-offset', as in the Cap'n Proto test
schemas.  Set it to `capnp2-indent-offset' for the style of workerd
configuration files."
  :type '(choice (const :tag "Twice capnp2-indent-offset" nil) integer)
  :safe #'capnp2--list-offset-p
  :group 'capnp2)

(defun capnp2--syntax-class-before ()
  "Return the syntax class of the character before point, or nil."
  (and (not (bobp)) (syntax-class (syntax-after (1- (point))))))

(defun capnp2--statement-start (pos)
  "Return the start of the statement containing POS.
The statement is delimited by the previous `;', `{' or `}' outside
strings, comments and parentheses.  Scanning is bounded by the
statement's length."
  (save-excursion
    (goto-char pos)
    (catch 'done
      (while t
        (forward-comment (- (point)))
        (let ((char (char-before))
              (class (capnp2--syntax-class-before)))
          (cond ((or (null char) (memq char '(?\; ?{ ?})) (eq class 4))
                 (throw 'done nil))
                ((memq class '(5 7 15))   ; close paren, string, fence
                 (condition-case nil
                     (goto-char (scan-sexps (point) -1))
                   (scan-error (throw 'done nil))))
                (t (backward-char)
                   (skip-chars-backward "^;{}()[]\"\n"))))))
    (forward-comment (buffer-size))
    (point)))

(defun capnp2--column-at (pos)
  "Return the indentation of the line containing POS."
  (save-excursion (goto-char pos) (current-indentation)))

(defun capnp2--string-continuation ()
  "Return a column if the line continues a run of string literals.
Point is at the first non-blank character.  The column is that of
the first string on the previous code line, so concatenated
\"...\" strings and consecutive backtick lines line up."
  (when (looking-at "[\"`]")
    (save-excursion
      (forward-comment (- (point)))
      (when (memq (capnp2--syntax-class-before) '(7 15)) ; string, fence
        (let ((bol (save-excursion (backward-char) (line-beginning-position)))
              col)
          (while (and (memq (capnp2--syntax-class-before) '(7 15))
                      (condition-case nil (goto-char (scan-sexps (point) -1))
                        (scan-error nil))
                      (>= (point) bol))
            (setq col (current-column))
            (skip-chars-backward " \t"))
          col)))))

(defun capnp2--ordinal-column (start)
  "Return the column of the `@N' ordinal on the line at START, or nil."
  (save-excursion
    (goto-char start)
    (when (re-search-forward "@[0-9]" (line-end-position) t)
      (goto-char (match-beginning 0))
      (current-column))))

(defvar capnp2--prev-code-cache nil
  "During `capnp2--indent-region', cons of (LINE-BOL-MKR . PREV-CODE-MKR).")

(defun capnp2--prev-code-pos (pos)
  "Return the position immediately after the previous code token before POS.
Uses `capnp2--prev-code-cache' during `capnp2--indent-region' so runs of
comment lines do not re-scan earlier comments."
  (let* ((cache capnp2--prev-code-cache)
         (bol (save-excursion (goto-char pos) (line-beginning-position)))
         (prev-bol (and cache (marker-position (car cache)))))
    (if (and prev-bol (<= prev-bol pos)
             (save-excursion
               (goto-char prev-bol)
               (while (progn (skip-chars-forward " \t\n" pos)
                             (and (< (point) pos) (eq (char-after) ?#)))
                 (forward-line 1))
               (>= (point) pos)))
        (progn
          (set-marker (car cache) bol)
          (marker-position (cdr cache)))
      (let ((code (save-excursion
                    (goto-char pos)
                    (forward-comment (- (point)))
                    (point))))
        (when cache
          (set-marker (car cache) bol)
          (set-marker (cdr cache) code))
        code))))

(defun capnp2--indent-in-list (open)
  "Return the column for the current line inside the list opened at OPEN.
Point is at the first non-blank character."
  (let ((element
         (save-excursion
           (goto-char (1+ open))
           (skip-chars-forward " \t")
           (if (looking-at "#\\|$")
               (+ (capnp2--column-at open)
                  (or capnp2-indent-list-offset (* 2 capnp2-indent-offset)))
             (current-column)))))
    (cond ((memq (char-after) '(?\) ?\])) (capnp2--column-at open))
          ((capnp2--string-continuation))
          ((looking-at "#") element)
          (t (let ((prev (capnp2--prev-code-pos (point))))
               (if (or (= prev (1+ open)) (eq (char-before prev) ?,))
                   element
                 (+ element (* 2 capnp2-indent-offset))))))))

(defun capnp2--indent-in-block (open)
  "Return the column for the current line in the block opened at OPEN.
OPEN is nil at top level.  Point is at the first non-blank character."
  (let* ((base (if open
                   (+ (capnp2--column-at (capnp2--statement-start open))
                      capnp2-indent-offset)
                 0))
         (prev (capnp2--prev-code-pos (point)))
         (continued (save-excursion
                      (goto-char prev)
                      (not (or (eq (capnp2--syntax-class-before) 4)
                               (memq (char-before) '(nil ?\; ?{ ?})))))))
    (cond ((eq (char-after) ?})
           (max 0 (- base capnp2-indent-offset)))
          ((not continued) base)
          ((capnp2--string-continuation))
          (t (let ((start (capnp2--statement-start prev)))
               (cond ((and (looking-at "->") (capnp2--ordinal-column start)))
                     ((eq (char-after) ?{) (capnp2--column-at start))
                     (t (+ (capnp2--column-at start)
                           (* 2 capnp2-indent-offset)))))))))

(defun capnp2--calculate-indentation ()
  "Return the column the current line should have, or nil to keep it."
  (save-excursion
    (let* ((ppss (syntax-ppss (line-beginning-position)))
           (open (nth 1 ppss)))
      (back-to-indentation)
      (cond ((nth 8 ppss) nil)
            ((and open (memq (char-after open) '(?\( ?\[)))
             (capnp2--indent-in-list open))
            (t (capnp2--indent-in-block open))))))

(defun capnp2-indent-line ()
  "Indent the current line as Cap'n Proto schema code.
Indentation follows the style of the official Cap'n Proto schemas:
`capnp2-indent-offset' per block, twice that for continuation lines,
and `capnp2-indent-list-offset' inside a list whose opener ends its
line."
  (interactive)
  (let ((column (save-restriction
                  (widen)
                  (capnp2--calculate-indentation))))
    (cond ((null column) 'noindent)
          ((<= (current-column) (current-indentation))
           (indent-line-to column))
          (t (save-excursion (indent-line-to column))))))

(defun capnp2--indent-region (start end)
  "Indent each line between START and END.
Indenting only changes whitespace outside strings, which never changes
syntax properties, so propertize once instead of after every line."
  (let ((end (copy-marker end))
        (capnp2--prev-code-cache (cons (make-marker) (make-marker))))
    (save-restriction (widen) (syntax-propertize end))
    (unwind-protect
        (let ((syntax-propertize-function nil))
          (indent-region-line-by-line start end))
      (syntax-ppss-flush-cache end)
      (set-marker (car capnp2--prev-code-cache) nil)
      (set-marker (cdr capnp2--prev-code-cache) nil)
      (set-marker end nil))))

;;;; Navigation, xref, completion and the capnp tool

(declare-function flymake-make-diagnostic "flymake")
(declare-function flymake-diag-region "flymake")

(defun capnp2--safe-import-path-p (value)
  "Return non-nil if VALUE is a list of strings.
Entries are only ever read as local directory names, with file name
handlers disabled, so no entry can name a remote directory."
  (and (proper-list-p value) (seq-every-p #'stringp value)))

(defcustom capnp2-import-path '("/usr/local/include" "/usr/include")
  "Directories searched for absolute imports such as \"/capnp/c++.capnp\".
These are the directories you would pass to `capnp compile -I'.
Entries are local directory names, read with file name handlers
disabled.  Relative entries are expanded against the buffer's
`default-directory', and are ignored in a remote buffer.
The include directory of the installation of `capnp2-program', the
directory bin/../include, is searched as well, as capnp itself does."
  :type '(repeat directory)
  :safe #'capnp2--safe-import-path-p
  :group 'capnp2)

(defcustom capnp2-program "capnp"
  "The capnp program, used for checking, compiling and ids."
  :type 'string
  :risky t
  :group 'capnp2)

(defcustom capnp2-compile-command nil
  "Command prefix for `capnp2-compile'; the file name is appended.
When nil, check the file with `capnp2-program' \"compile -o-\" and
one -I option per existing directory searched for absolute imports,
see `capnp2-import-path', discarding the output.  Use for instance
\"capnp compile -oc++\" to generate code."
  :type '(choice (const :tag "Default" nil) string)
  :risky t
  :group 'capnp2)

(defcustom capnp2-imenu-include-members nil
  "Non-nil means imenu also lists fields, methods and enumerants."
  :type 'boolean
  :safe #'booleanp
  :group 'capnp2)

;;;;; Parsing

;; A schema is a tree of statements, each ending in `;' or a `{...}'
;; block, which is all the structure navigation needs.

(cl-defstruct (capnp2--decl (:constructor capnp2--make-decl) (:copier nil))
  "A declaration.  The root has KIND `file' and FILE, a buffer or file name."
  kind name pos start body end ordinal target parent children file)

(defconst capnp2--type-kinds '(struct enum interface annotation const using)
  "Declaration kinds that `beginning-of-defun' and imenu visit.")

(defun capnp2--skip-statement ()
  "Move past the `;' or `{' ending the statement at point.
Stop before a `}' that closes the enclosing block instead."
  (goto-char (capnp2--statement-bound (point) t))
  (when (eq (char-before) ?})
    (backward-char)))

(defun capnp2--parse-int (string)
  "Parse the Cap'n Proto integer literal STRING."
  (cond ((string-match "\\`0[xX]" string) (string-to-number (substring string 2) 16))
        ((string-prefix-p "0" string) (string-to-number string 8))
        (t (string-to-number string))))

(defun capnp2--expression-text (beg end)
  "Return the text from BEG to END without comments and whitespace.
Double-quoted strings are kept whole, so a `#' inside one stays."
  (let (parts)
    (save-excursion
      (goto-char beg)
      (while (progn (skip-chars-forward " \t\n" end) (< (point) end))
        (let ((start (point)))
          (pcase (char-after)
            (?# (forward-line 1))
            (?\"
             (forward-char)
             (while (progn (skip-chars-forward "^\"\\\\\n" end)
                           (and (< (point) end) (eq (char-after) ?\\)))
               (goto-char (min end (+ (point) 2))))
             (when (and (< (point) end) (eq (char-after) ?\"))
               (forward-char))
             (push (buffer-substring-no-properties start (point)) parts))
            (_ (skip-chars-forward "^ \t\n#\"" end)
               (push (buffer-substring-no-properties start (point)) parts))))))
    (apply #'concat (nreverse parts))))

(defun capnp2--match-header (decl end)
  "Fill DECL from the statement header at point, which ends at END.
Return non-nil if the header was recognized."
  (let ((id capnp2--ident-re)
        (ws "\\(?:[ \t\n]\\|#[^\n]*\n\\)*")
        (ws1 "\\(?:[ \t\n]\\|#[^\n]*\n\\)+")
        (start (point)))
    (cond
     ((looking-at (concat "\\(struct\\|enum\\|interface\\|annotation\\|const\\)"
                          ws1 "\\(" id "\\)"))
      (setf (capnp2--decl-kind decl) (intern (match-string 1))
            (capnp2--decl-name decl) (match-string-no-properties 2)
            (capnp2--decl-pos decl) (match-beginning 2)))
     ((and (looking-at (concat "\\(" id "\\)" ws
                               "\\(?:@\\(0[xX][0-9a-fA-F]+\\|[0-9]+\\)!?" ws "\\)?"
                               "\\(?::" ws "\\(union\\|group\\)\\_>\\)?"))
           (or (match-beginning 2) (match-beginning 3)))
      (setf (capnp2--decl-kind decl)
            (cond ((match-beginning 3) (intern (match-string 3)))
                  (t (pcase (capnp2--decl-kind (capnp2--decl-parent decl))
                       ('enum 'enumerant)
                       ('interface 'method)
                       (_ 'field))))
            (capnp2--decl-name decl) (match-string-no-properties 1)
            (capnp2--decl-pos decl) (match-beginning 1)
            (capnp2--decl-ordinal decl)
            (and (match-beginning 2) (capnp2--parse-int (match-string 2)))))
     ((looking-at (concat "using\\_>" ws "\\(?:\\(" id "\\)" ws "=\\)?" ws))
      (let ((target (string-trim-right (capnp2--expression-text (match-end 0) end)
                                       ";+")))
        (setf (capnp2--decl-kind decl) 'using
              (capnp2--decl-target decl) target
              (capnp2--decl-pos decl) (or (match-beginning 1) start)
              (capnp2--decl-name decl)
              (or (match-string-no-properties 1)
                  (and (string-match (concat "\\.\\(" id "\\)\\'") target)
                       (match-string 1 target))))))
     ((looking-at "union\\_>")
      (setf (capnp2--decl-kind decl) 'union
            (capnp2--decl-pos decl) start)))
    (when (capnp2--decl-kind decl)
      (setf (capnp2--decl-start decl) start))))

(defun capnp2--parse-header (start end parent)
  "Return a declaration in PARENT for the statement from START to END.
When the header is not recognized at START, try each following line,
so that a half-typed line does not hide the declaration after it.
Lines inside parentheses opened in the statement are not tried."
  (let ((decl (capnp2--make-decl :start start :parent parent))
        (depth (car (syntax-ppss start))))
    (goto-char start)
    (while (and (< (point) end)
                (not (and (<= (car (syntax-ppss)) depth)
                          (not (nth 8 (syntax-ppss)))
                          (capnp2--match-header decl end))))
      (forward-line 1)
      (skip-chars-forward " \t"))
    (goto-char end)
    decl))

(defun capnp2--parse-body (parent)
  "Parse statements up to a closing brace or the end; return them.
The statements become children of PARENT."
  (let (children)
    (while (progn (forward-comment (buffer-size))
                  (not (or (eobp) (eq (char-after) ?}))))
      (let* ((start (point))
             (decl (progn (capnp2--skip-statement)
                          (capnp2--parse-header start (point) parent))))
        (when (eq (char-before) ?{)
          (setf (capnp2--decl-body decl) (point)
                (capnp2--decl-children decl) (capnp2--parse-body decl))
          (unless (eobp) (forward-char)))
        (setf (capnp2--decl-end decl) (point))
        (push decl children)))
    (nreverse children)))

(defun capnp2--parse (file)
  "Parse the current buffer and return its root declaration for FILE.
A `}' without an opener is skipped."
  (save-excursion
    (save-restriction
      (widen)
      (with-syntax-table capnp2-mode-syntax-table
        (goto-char (point-min))
        (let ((root (capnp2--make-decl :kind 'file :file file :pos (point-min)
                                       :start (point-min) :body (point-min)
                                       :end (point-max)))
              children)
          (while (progn (setq children (nconc children (capnp2--parse-body root)))
                        (not (eobp)))
            (forward-char))
          (setf (capnp2--decl-children root) children)
          root)))))

(defvar-local capnp2--tree-cache nil
  "Cons of the `buffer-chars-modified-tick' and the parse tree.")

(defun capnp2--tree ()
  "Return the parse tree of the current buffer."
  (let ((tick (buffer-chars-modified-tick)))
    (unless (eq (car capnp2--tree-cache) tick)
      (setq capnp2--tree-cache
            (cons tick (save-match-data (capnp2--parse (current-buffer))))))
    (cdr capnp2--tree-cache)))

(defvar capnp2--file-cache (make-hash-table :test #'equal)
  "Map file names to (MODIFICATION-TIME . TREE) for imported files.")

(defun capnp2--file-tree (file)
  "Return the parse tree of FILE, from its buffer if it is visited.
Return nil if FILE cannot be read."
  (let ((buffer (let ((file-name-handler-alist nil))
                  (find-buffer-visiting file))))
    (if buffer
        (with-current-buffer buffer (capnp2--tree))
      (let ((mtime (let ((file-name-handler-alist nil))
                     (file-attribute-modification-time (file-attributes file))))
            (cached (gethash file capnp2--file-cache)))
        (if (equal (car cached) mtime)
            (cdr cached)
          (condition-case nil
              (let ((tree (with-temp-buffer
                            (let ((file-name-handler-alist nil))
                              (insert-file-contents file))
                            (setq-local syntax-propertize-function
                                        #'capnp2--syntax-propertize)
                            (capnp2--parse file))))
                (puthash file (cons mtime tree) capnp2--file-cache)
                tree)
            (file-error nil)))))))

(defun capnp2--root (decl)
  "Return the root of the tree containing DECL."
  (while (capnp2--decl-parent decl)
    (setq decl (capnp2--decl-parent decl)))
  decl)

(defun capnp2--flatten (decl)
  "Return all declarations below DECL in buffer order."
  (mapcan (lambda (child) (cons child (capnp2--flatten child)))
          (capnp2--decl-children decl)))

(defun capnp2--qualified-name (decl)
  "Return the dotted name of DECL, such as \"Outer.Inner\"."
  (let (names)
    (while (capnp2--decl-parent decl)
      (when (capnp2--decl-name decl)
        (push (capnp2--decl-name decl) names))
      (setq decl (capnp2--decl-parent decl)))
    (string-join names ".")))

(defun capnp2--decl-at (pos &optional pred)
  "Return the innermost declaration containing POS that satisfies PRED."
  (let ((decl (capnp2--tree)) found)
    (while (setq decl (seq-find (lambda (child)
                                  (let ((end (capnp2--decl-end child)))
                                    (and (<= (capnp2--decl-start child) pos)
                                         (or (< pos end)
                                             (and (= pos end (point-max))
                                                  (capnp2--decl-body child)
                                                  (not (eq (char-before end) ?})))))))
                                (capnp2--decl-children decl)))
      (when (and (capnp2--decl-kind decl) (or (null pred) (funcall pred decl)))
        (setq found decl)))
    found))

(defun capnp2--scope-at (pos)
  "Return the innermost declaration with POS in its body, or the root."
  (or (capnp2--decl-at pos (lambda (decl)
                             (and (capnp2--decl-body decl)
                                  (<= (capnp2--decl-body decl) pos))))
      (capnp2--tree)))

;;;;; Imenu, which-function and defuns

(defconst capnp2--imenu-categories
  '((struct . "Structs") (enum . "Enums") (interface . "Interfaces")
    (annotation . "Annotations") (const . "Constants") (using . "Aliases"))
  "Top-level imenu categories by declaration kind.")

(defun capnp2--imenu-shown-p (decl)
  "Return non-nil if imenu lists DECL."
  (and (capnp2--decl-name decl)
       (or (memq (capnp2--decl-kind decl) capnp2--type-kinds)
           (and capnp2-imenu-include-members
                (memq (capnp2--decl-kind decl)
                      '(field method enumerant group union))))))

(defun capnp2--imenu-entries (decl)
  "Return (KIND . IMENU-ITEM) pairs for the declarations in DECL.
A declaration with listed children becomes a submenu whose first
item is the declaration itself."
  (mapcan (lambda (child)
            (if (not (capnp2--imenu-shown-p child))
                (capnp2--imenu-entries child)
              (let ((item (cons (capnp2--decl-name child) (capnp2--decl-pos child)))
                    (kids (mapcar #'cdr (capnp2--imenu-entries child))))
                (list (cons (capnp2--decl-kind child)
                            (if kids (cons (car item) (cons item kids)) item))))))
          (capnp2--decl-children decl)))

(defun capnp2-imenu-create-index ()
  "Return an imenu index of the declarations, grouped by kind."
  (let ((entries (capnp2--imenu-entries (capnp2--tree))))
    (delq nil (mapcar (lambda (category)
                        (let ((items (seq-filter (lambda (entry)
                                                   (eq (car entry) (car category)))
                                                 entries)))
                          (and items (cons (cdr category) (mapcar #'cdr items)))))
                      capnp2--imenu-categories))))

(defun capnp2-current-defun ()
  "Return the dotted name of the declaration at point, or nil."
  (let ((decl (capnp2--decl-at (point) #'capnp2--decl-name)))
    (and decl (capnp2--qualified-name decl))))

(defun capnp2--defuns ()
  "Return the declarations that count as defuns, in buffer order."
  (seq-filter (lambda (decl) (memq (capnp2--decl-kind decl) capnp2--type-kinds))
              (capnp2--flatten (capnp2--tree))))

(defun capnp2-beginning-of-defun (&optional arg)
  "Move to the start of the ARGth previous declaration, at any depth.
With negative ARG, move to the start of the -ARGth next one.
Return non-nil if there was such a declaration."
  (setq arg (or arg 1))
  (let* ((here (point))
         (starts (mapcar #'capnp2--decl-start (capnp2--defuns)))
         (before (nreverse (seq-filter (lambda (start) (< start here)) starts)))
         (after (seq-filter (lambda (start) (> start here)) starts))
         (target (cond ((> arg 0) (nth (1- arg) before))
                       ((< arg 0) (nth (- -1 arg) after))
                       (t here))))
    (when target
      (goto-char target))))

(defun capnp2-end-of-defun (&rest _)
  "Move to the end of the declaration starting at or containing point."
  (let ((decl (or (seq-find (lambda (decl) (= (capnp2--decl-start decl) (point)))
                            (capnp2--defuns))
                  (capnp2--decl-at (point) (lambda (decl)
                                             (memq (capnp2--decl-kind decl)
                                                   capnp2--type-kinds))))))
    (when decl
      (goto-char (capnp2--decl-end decl)))))

;;;;; Imports and name resolution

(defun capnp2--unquote (dir)
  "Return directory DIR without a leading \"/:\" quote."
  (if (string-prefix-p "/:" dir)
      (let ((rest (substring dir 2)))
        (if (string-empty-p rest) "/" rest))
    dir))

(defun capnp2--local-dir (dir)
  "Return DIR, unquoted, if it is a local directory name, else nil."
  (and dir (not (file-remote-p dir)) (capnp2--unquote dir)))

(defun capnp2--local-name (name dir)
  "Return NAME expanded against the local directory DIR and resolved.
File name handlers are disabled, so every spelling of NAME is read as
a local file name and none reaches Tramp.  The result has no symbolic
links and no \"..\" components.  Return nil if NAME cannot be
resolved, as for a cycle of symbolic links."
  (let ((file-name-handler-alist nil))
    (condition-case nil
        (file-truename (expand-file-name name dir))
      (error nil))))

(defun capnp2--import-dirs ()
  "Return the existing local directories searched for absolute imports."
  (let* ((program (executable-find capnp2-program))
         (base (capnp2--local-dir default-directory))
         (entries (mapcar (lambda (dir)
                            (and (stringp dir)
                                 (or base (file-name-absolute-p dir))
                                 (capnp2--local-name dir (or base "/"))))
                          capnp2-import-path)))
    (let ((file-name-handler-alist nil))
      (seq-filter #'file-directory-p
                  (delete-dups
                   (mapcar #'directory-file-name
                           (delq nil
                                 (append entries
                                         (and program
                                              (list (capnp2--local-name
                                                     "../include"
                                                     (file-name-directory
                                                      (file-truename
                                                       (expand-file-name program "/"))))))))))))))

(defun capnp2--import-file (name dir)
  "Return the local file NAME names relative to the local directory DIR.
Return nil unless it is a readable regular file.  Also return nil when
a file name handler would claim the resolved name, since visiting it
from xref would then not open the local file."
  (let ((file (capnp2--local-name name dir)))
    (and file
         (not (find-file-name-handler file 'insert-file-contents))
         (let ((file-name-handler-alist nil))
           (and (file-regular-p file) (file-readable-p file)))
         file)))

(defun capnp2--find-import (path root)
  "Return the file PATH names when imported from the file of ROOT, or nil.
Imports are followed only from local files."
  (let* ((source (capnp2--decl-file root))
         (base (if (bufferp source)
                   (capnp2--local-dir (buffer-local-value 'default-directory source))
                 (let ((file-name-handler-alist nil))
                   (file-name-directory source)))))
    (and base
         (if (string-prefix-p "/" path)
             (seq-some (lambda (dir) (capnp2--import-file (concat dir path) "/"))
                       (capnp2--import-dirs))
           (capnp2--import-file path base)))))

(defun capnp2--nav-member (decl name)
  "Return the child of DECL called NAME, looking inside unnamed unions."
  (seq-some (lambda (child)
              (cond ((equal name (capnp2--decl-name child)) child)
                    ((and (eq (capnp2--decl-kind child) 'union)
                          (null (capnp2--decl-name child)))
                     (capnp2--nav-member child name))))
            (capnp2--decl-children decl)))

(defun capnp2--lookup (name scope)
  "Return the declaration NAME refers to inside SCOPE or its parents."
  (let (found)
    (while (and scope (not (setq found (capnp2--nav-member scope name))))
      (setq scope (capnp2--decl-parent scope)))
    found))

(defun capnp2--strip-brands (name)
  "Return NAME without its parenthesized brand arguments, nested or not."
  (let ((previous nil))
    (while (not (equal name previous))
      (setq previous name
            name (replace-regexp-in-string "([^()]*)" "" name)))
    name))

(defun capnp2--follow (decl depth)
  "Return what DECL stands for: the target of an alias, else DECL.
DEPTH counts the aliases followed so far."
  (let ((target (capnp2--decl-target decl)))
    (or (and (eq (capnp2--decl-kind decl) 'using)
             (setq target (capnp2--strip-brands target))
             (if (string-match "\\`import[ \t\n]*\"\\([^\"]*\\)\"[ \t\n]*\\(.*\\)" target)
                 (let* ((rest (match-string 2 target))
                        (file (capnp2--find-import (match-string 1 target)
                                                   (capnp2--root decl)))
                        (root (and file (capnp2--file-tree file))))
                   (if (and root (not (string-empty-p rest)))
                       (capnp2--resolve rest root depth)
                     root))
               (capnp2--resolve target (capnp2--decl-parent decl) depth)))
        decl)))

(defun capnp2--resolve (name scope &optional depth)
  "Return the declaration the dotted NAME refers to when written in SCOPE.
Aliases are followed, through imports.  A leading dot starts at the
file scope.  DEPTH limits alias chains."
  (setq depth (1+ (or depth 0)))
  (let* ((parts (split-string name "\\." t))
         (decl (and parts (< depth 10)
                    (if (string-prefix-p "." name)
                        (capnp2--nav-member (capnp2--root scope) (car parts))
                      (capnp2--lookup (car parts) scope)))))
    (dolist (part (cdr parts))
      (setq decl (and decl (capnp2--nav-member (capnp2--follow decl depth) part))))
    (and decl (capnp2--follow decl depth))))

(defun capnp2--imported-trees (root)
  "Return the trees of the files imported by `using' declarations in ROOT."
  (delete-dups
   (delq nil (mapcar (lambda (decl)
                       (let ((target (capnp2--decl-target decl)))
                         (and target
                              (string-match "\\`import[ \t\n]*\"\\([^\"]*\\)\"" target)
                              (let ((file (capnp2--find-import (match-string 1 target) root)))
                                (and file (capnp2--file-tree file))))))
                     (capnp2--flatten root)))))

;;;;; Xref

(defun capnp2--xref-backend ()
  "Return the xref backend for `capnp2-mode'."
  'capnp2)

(defun capnp2--import-string (string-start)
  "Return the contents of the string at STRING-START if it is imported."
  (save-excursion
    (goto-char string-start)
    (forward-comment (- (point)))
    (when (looking-back "\\_<\\(?:import\\|embed\\)" (line-beginning-position))
      (goto-char (1+ string-start))
      (buffer-substring-no-properties (point) (progn (skip-chars-forward "^\"\n")
                                                     (point))))))

(defun capnp2--identifier-at-point ()
  "Return the dotted name at point, or a quoted import path."
  (let ((ppss (syntax-ppss)))
    (cond ((nth 4 ppss) nil)
          ((nth 3 ppss)
           (let ((path (capnp2--import-string (nth 8 ppss))))
             (and path (concat "\"" path "\""))))
          (t (save-excursion
               (skip-chars-forward "$")
               (skip-chars-forward "A-Za-z0-9_")
               (let ((end (point)))
                 (skip-chars-backward "A-Za-z0-9_.")
                 (and (looking-at "\\.?[A-Za-z_]")
                      (string-trim-right (buffer-substring-no-properties (point) end)
                                         "\\.+"))))))))

(defun capnp2--definitions (identifier pos)
  "Return the declarations IDENTIFIER refers to when written at POS.
A quoted IDENTIFIER is an import path and yields the file's root."
  (let ((tree (capnp2--tree)))
    (if (string-match "\\`\"\\(.*\\)\"\\'" identifier)
        (let* ((file (capnp2--find-import (match-string 1 identifier) tree))
               (imported (and file (capnp2--file-tree file))))
          (and imported (list imported)))
      (let ((found (capnp2--resolve identifier (capnp2--scope-at pos)))
            (suffix (concat "." identifier)))
        (if found
            (list found)
          (seq-filter (lambda (decl)
                        (let ((name (capnp2--qualified-name decl)))
                          (or (equal name identifier) (string-suffix-p suffix name))))
                      (mapcan #'capnp2--flatten
                              (cons tree (capnp2--imported-trees tree)))))))))

(defun capnp2--xref (decl)
  "Return an xref item for DECL."
  (let* ((source (capnp2--decl-file (capnp2--root decl)))
         (pos (capnp2--decl-pos decl))
         (summary (if (capnp2--decl-parent decl)
                      (format "%s %s" (capnp2--decl-kind decl) (capnp2--qualified-name decl))
                    (if (bufferp source)
                        (or (buffer-file-name source) (buffer-name source))
                      source))))
    (xref-make summary
               (if (bufferp source)
                   (xref-make-buffer-location source pos)
                 (condition-case nil
                     (with-temp-buffer
                       (let ((file-name-handler-alist nil))
                         (insert-file-contents source))
                       (goto-char pos)
                       (xref-make-file-location source (line-number-at-pos) (current-column)))
                   (file-error (xref-make-file-location source 1 0)))))))

(cl-defmethod xref-backend-identifier-at-point ((_backend (eql capnp2)))
  "Return the dotted name or import path at point."
  (capnp2--identifier-at-point))

(cl-defmethod xref-backend-definitions ((_backend (eql capnp2)) identifier)
  "Return the definitions of IDENTIFIER, resolved from point."
  (mapcar #'capnp2--xref (capnp2--definitions identifier (point))))

(cl-defmethod xref-backend-identifier-completion-table ((_backend (eql capnp2)))
  "Return the dotted names of declarations, including through imports."
  (let ((tree (capnp2--tree)))
    (delete-dups
     (mapcan (lambda (decl)
               (let ((name (capnp2--qualified-name decl))
                     (target (capnp2--follow decl 0)))
                 (cons name
                       (and (eq (capnp2--decl-kind decl) 'using)
                            (eq (capnp2--decl-kind target) 'file)
                            (mapcar (lambda (imported)
                                      (concat name "." (capnp2--qualified-name imported)))
                                    (seq-filter #'capnp2--decl-name
                                                (capnp2--flatten target)))))))
             (seq-filter #'capnp2--decl-name (capnp2--flatten tree))))))

;;;;; Completion

(defconst capnp2--keywords
  '("annotation" "const" "embed" "enum" "extends" "false" "group" "import"
    "inf" "interface" "nan" "stream" "struct" "true" "union" "using" "void")
  "Cap'n Proto keywords.")

(defun capnp2--nav-member-names (decl)
  "Return the names of the members of DECL, including unnamed unions'."
  (mapcan (lambda (child)
            (if (capnp2--decl-name child)
                (list (capnp2--decl-name child))
              (and (eq (capnp2--decl-kind child) 'union)
                   (capnp2--nav-member-names child))))
          (capnp2--decl-children decl)))

(defun capnp2--import-table (dir)
  "Return a completion table of import paths relative to DIR.
Paths starting with \"/\" complete against `capnp2-import-path'.
File name handlers are disabled, so only local files are listed, and
nothing is listed when DIR is remote."
  (let ((dirs (capnp2--import-dirs))
        (dir (capnp2--local-dir dir)))
    (lambda (string pred action)
      (when dir
        (let ((file-name-handler-alist nil))
          (complete-with-action
           action
           (if (string-prefix-p "/" string)
               (apply #'completion-table-merge
                      (mapcar (lambda (include)
                                (completion-table-subvert #'completion-file-name-table
                                                          "/" (file-name-as-directory include)))
                              dirs))
             (lambda (string pred action)
               (let ((default-directory dir))
                 (completion-file-name-table string pred action))))
           string pred))))))

(defun capnp2-completion-at-point ()
  "Complete keywords, types, declared names and import paths at point.
After \"Name.\", complete the members of Name, through imports."
  (let ((ppss (syntax-ppss)))
    (cond
     ((nth 4 ppss) nil)
     ((nth 3 ppss)
      (let ((start (nth 8 ppss)))
        (when (capnp2--import-string start)
          (list (1+ start)
                (save-excursion (goto-char (1+ start))
                                (skip-chars-forward "^\"\n")
                                (point))
                (capnp2--import-table default-directory)
                :exclusive 'no))))
     (t
      (let ((beg (save-excursion (skip-chars-backward "A-Za-z0-9_") (point)))
            (end (save-excursion (skip-chars-forward "A-Za-z0-9_") (point))))
        (unless (save-excursion (goto-char beg) (looking-at "[0-9]"))
          (if (eq (char-before beg) ?.)
              (let* ((qualifier (save-excursion
                                  (goto-char (1- beg))
                                  (buffer-substring-no-properties
                                   (progn (skip-chars-backward "A-Za-z0-9_.") (point))
                                   (1- beg))))
                     (decl (if (string-empty-p qualifier)
                               (capnp2--tree)
                             (capnp2--resolve qualifier (capnp2--scope-at beg)))))
                (when decl
                  (list beg end (capnp2--nav-member-names decl) :exclusive 'no)))
            (list beg end
                  (delete-dups
                   (append capnp2--keywords capnp2--builtin-types
                           (delq nil (mapcar #'capnp2--decl-name
                                             (capnp2--flatten (capnp2--tree))))))
                  :exclusive 'no))))))))

;;;;; Flymake and compilation

(defconst capnp2--error-regexp
  (concat "^\\([^:\n]+\\):\\([0-9]+\\)\\(?::\\([0-9]+\\)\\(?:-\\([0-9]+\\)\\)?\\)?"
          ": \\(?:error\\|\\(warning\\)\\): \\(.*\\)$")
  "Regexp matching capnp diagnostics.
Groups: 1 file, 2 line, 3 column, 4 end column, 5 warning, 6 message.")

(define-compilation-mode capnp2-compilation-mode "capnp-compile"
  "Compilation mode for capnp output."
  (setq-local compilation-error-regexp-alist
              `((,capnp2--error-regexp 1 2 (3 . 4) (5)))))

(defun capnp2--import-args ()
  "Return the -I arguments for capnp."
  (mapcan (lambda (dir) (list "-I" dir)) (capnp2--import-dirs)))

(defvar-local capnp2--flymake-process nil
  "The running `capnp2-flymake' process, if any.")

(defun capnp2--flymake-diagnostics (source name output)
  "Return flymake diagnostics for SOURCE from capnp OUTPUT.
NAME is the file name capnp was given; messages about other files
are reported on the first line."
  (with-current-buffer output
    (goto-char (point-min))
    (let (diagnostics)
      (while (re-search-forward capnp2--error-regexp nil t)
        (let* ((line (string-to-number (match-string 2)))
               (col (and (match-beginning 3) (string-to-number (match-string 3))))
               (end-col (and (match-beginning 4) (string-to-number (match-string 4))))
               (type (if (match-beginning 5) :warning :error))
               (message (match-string 6)))
          (unless (equal (match-string 1) name)
            (setq message (format "%s:%d: %s" (match-string 1) line message)
                  line 1 col nil end-col nil))
          (let ((region (with-current-buffer source
                          (if end-col
                              (save-excursion
                                (save-restriction
                                  (widen)
                                  (goto-char (point-min))
                                  (forward-line (1- line))
                                  (let ((eol (line-end-position)))
                                    (cons (min eol (+ (point) col -1))
                                          (min eol (+ (point) end-col -1))))))
                            (flymake-diag-region source line col)))))
            (push (flymake-make-diagnostic source (car region) (cdr region) type message)
                  diagnostics))))
      (nreverse diagnostics))))

(defun capnp2--flymake-cleanup ()
  "Stop any running `capnp2-flymake' process for the current buffer."
  (when (process-live-p capnp2--flymake-process)
    (delete-process capnp2--flymake-process)))

(defun capnp2-flymake (report-fn &rest _)
  "Check the buffer with `capnp compile -o-' for Flymake.
With -o-, capnp runs no plugin and writes its request to standard
output, which is discarded; errors come on standard error.  A
modified buffer, or one without a file, is written to a hidden
temporary file next to its file, so that relative imports resolve, or
in variable `temporary-file-directory' if that directory is not
writable.  Call REPORT-FN with the result."
  (if (file-remote-p (or buffer-file-name default-directory))
      (funcall report-fn :panic :explanation "Remote buffers are not supported")
    (let ((program (or (executable-find capnp2-program)
                       (error "Cannot find %s" capnp2-program))))
      (capnp2--flymake-cleanup)
      (let* ((source (current-buffer))
             (file buffer-file-name)
             (dir (if file (file-name-directory file) default-directory))
             (temp nil)
             (stderr nil)
             (stderr-buf nil)
             (process nil)
             (finished nil)
             (started nil))
        (unwind-protect
            (progn
              (setq temp (and (or (null file) (buffer-modified-p))
                              (save-restriction
                                (widen)
                                (make-temp-file
                                 (expand-file-name
                                  ".flymake-"
                                  (if (file-writable-p dir) dir temporary-file-directory))
                                 nil ".capnp" (buffer-string)))))
              (let* ((input (or temp file))
                     (name (file-name-nondirectory input))
                     (default-directory (file-name-directory input))
                     (finish
                      (lambda ()
                        (when (and (not finished)
                                   process
                                   (not (process-live-p process))
                                   (not (process-live-p stderr)))
                          (setq finished t)
                          (unwind-protect
                              (when (and (buffer-live-p source)
                                         (eq process (buffer-local-value
                                                      'capnp2--flymake-process source)))
                                (let ((diags (capnp2--flymake-diagnostics
                                              source name stderr-buf)))
                                  (if (and (eq (process-status process) 'exit)
                                           (or (zerop (process-exit-status process)) diags))
                                      (funcall report-fn diags)
                                    (funcall report-fn :panic
                                             :explanation
                                             (format (if (eq (process-status process) 'signal)
                                                         "%s killed by signal %s"
                                                       "%s exited with status %s")
                                                     capnp2-program
                                                     (process-exit-status process))))))
                            (when (and temp (file-exists-p temp)) (delete-file temp))
                            (when (buffer-live-p stderr-buf) (kill-buffer stderr-buf)))))))
                (setq stderr-buf (generate-new-buffer " *capnp2-flymake*")
                      stderr (make-pipe-process
                              :name "capnp2-flymake-stderr" :noquery t
                              :buffer stderr-buf
                              :sentinel (lambda (_pipe _event) (funcall finish)))
                      process (make-process
                               :name "capnp2-flymake" :noquery t :connection-type 'pipe
                               :command `(,program "compile" "-o-"
                                                   ,@(capnp2--import-args) "--" ,name)
                               :filter #'ignore
                               :sentinel (lambda (_proc _event) (funcall finish))
                               :stderr stderr)
                      capnp2--flymake-process process
                      started t)))
          (unless started
            (when (process-live-p stderr) (delete-process stderr))
            (when (buffer-live-p stderr-buf) (kill-buffer stderr-buf))
            (when (and temp (file-exists-p temp)) (delete-file temp))))))))

(defun capnp2--compile-default-command ()
  "Return the default command of `capnp2-compile'."
  (let ((file (shell-quote-argument
               (file-name-nondirectory (or buffer-file-name
                                           (user-error "Buffer is not visiting a file"))))))
    (if capnp2-compile-command
        (concat capnp2-compile-command " " file)
      (concat (mapconcat #'shell-quote-argument
                         `(,capnp2-program "compile" "-o-" ,@(capnp2--import-args) "--")
                         " ")
              " " file " >" null-device))))

(defun capnp2-compile (command)
  "Run COMMAND in `capnp2-compilation-mode'.
The default COMMAND runs `capnp compile' on this file.  Prompt for
the command when variable `compilation-read-command' is non-nil or
with a prefix argument."
  (interactive
   (let ((default (capnp2--compile-default-command)))
     (list (if (or compilation-read-command current-prefix-arg)
               (compilation-read-command default)
             default))))
  (save-some-buffers (not compilation-ask-about-save)
                     compilation-save-buffers-predicate)
  (compilation-start command #'capnp2-compilation-mode))

;;;;; Ids and ordinals

(defun capnp2--random-bytes ()
  "Return 32 random bytes as a unibyte string.
The `iv-auto' object of `secure-hash' reads from the system's
getrandom.  The fallback mixes `random', whose seed has only 32 bits,
with the time and process id."
  (condition-case nil
      (secure-hash 'sha256 'iv-auto 32 nil t)
    (error (secure-hash 'sha256 (format "%S" (list (random) (random) (current-time)
                                                   (emacs-pid) (buffer-file-name)))
                        nil nil t))))

(defun capnp2-generate-id ()
  "Return a new unique id such as \"@0xdbb9ad1f14bf0b36\".
Like `capnp id', it has 64 bits with the high bit set."
  (let ((bytes (append (substring (capnp2--random-bytes) 0 8) nil)))
    (setcar bytes (logior #x80 (car bytes)))
    (concat "@0x" (mapconcat (lambda (byte) (format "%02x" byte)) bytes ""))))

(defun capnp2-insert-file-id (&optional use-capnp)
  "Insert a new unique id at point.
At the start of a statement, insert a file id such as
\"@0xdbb9ad1f14bf0b36;\"; elsewhere, such as after a struct name,
insert just the id.  With prefix argument USE-CAPNP, get it from
`capnp id'."
  (interactive "P")
  (let ((id (if use-capnp
                (car (process-lines (or (executable-find capnp2-program)
                                        (user-error "Cannot find %s" capnp2-program))
                                    "id"))
              (capnp2-generate-id)))
        (statement-start (save-excursion
                           (forward-comment (- (point)))
                           (or (bobp) (memq (char-before) '(?\; ?{ ?}))))))
    (unless (or (bolp) (memq (char-before) '(?\s ?\t)))
      (insert " "))
    (insert id (if statement-start ";" ""))))

(defun capnp2--ordinals (decl)
  "Return the ordinals used by the members of DECL.
Groups and unions share the ordinal space of their struct."
  (mapcan (lambda (child)
            (and (memq (capnp2--decl-kind child) '(field method enumerant group union))
                 (append (and (capnp2--decl-ordinal child)
                              (list (capnp2--decl-ordinal child)))
                         (capnp2--ordinals child))))
          (capnp2--decl-children decl)))

(defun capnp2-next-ordinal (&optional pos)
  "Return the next free ordinal of the struct, interface or enum at POS.
Return nil when POS is not inside the body of one."
  (setq pos (or pos (point)))
  (let ((scope (capnp2--decl-at pos (lambda (decl)
                                      (and (memq (capnp2--decl-kind decl)
                                                 '(struct interface enum))
                                           (capnp2--decl-body decl)
                                           (<= (capnp2--decl-body decl) pos))))))
    (and scope (1+ (apply #'max -1 (capnp2--ordinals scope))))))

(defun capnp2-insert-next-ordinal ()
  "Insert \"@N\", the next free ordinal of the enclosing scope.
N is one more than the largest ordinal in the enclosing struct
\(including its groups and unions), interface or enum."
  (interactive)
  (let ((ordinal (or (capnp2-next-ordinal)
                     (user-error "Not inside a struct, interface or enum"))))
    (unless (or (bolp) (memq (char-before) '(?\s ?\t)))
      (insert " "))
    (insert (format "@%d" ordinal))))

;;;; Mode

(defvar capnp2-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-c") #'capnp2-compile)
    (define-key map (kbd "C-c C-i") #'capnp2-insert-file-id)
    (define-key map (kbd "C-c C-o") #'capnp2-insert-next-ordinal)
    map)
  "Keymap for `capnp2-mode'.")

(easy-menu-define capnp2-mode-menu capnp2-mode-map
  "Menu for `capnp2-mode'."
  '("Cap'n Proto"
    ["Compile" capnp2-compile]
    ["Insert unique id" capnp2-insert-file-id]
    ["Insert next ordinal" capnp2-insert-next-ordinal]))

;;;###autoload
(define-derived-mode capnp2-mode prog-mode "Cap'n Proto"
  "Major mode for editing Cap'n Proto schema files.

\\{capnp2-mode-map}"
  :syntax-table capnp2-mode-syntax-table
  (setq-local comment-start "# ")
  (setq-local comment-end "")
  (setq-local comment-start-skip "#+[ \t]*")
  (setq-local parse-sexp-ignore-comments t)
  (setq-local syntax-propertize-function #'capnp2--syntax-propertize)
  (add-hook 'syntax-propertize-extend-region-functions
            #'capnp2--extend-syntax-propertize nil t)
  (setq-local font-lock-defaults '(capnp2-font-lock-keywords))
  (add-hook 'font-lock-extend-region-functions #'capnp2--extend-region nil t)
  (setq-local indent-line-function #'capnp2-indent-line)
  (setq-local indent-region-function #'capnp2--indent-region)
  (setq-local indent-tabs-mode nil)
  (setq-local electric-indent-chars (append "})]" electric-indent-chars))
  (setq-local imenu-create-index-function #'capnp2-imenu-create-index)
  (setq-local beginning-of-defun-function #'capnp2-beginning-of-defun)
  (setq-local end-of-defun-function #'capnp2-end-of-defun)
  (setq-local add-log-current-defun-function #'capnp2-current-defun)
  (add-hook 'which-func-functions #'capnp2-current-defun nil t)
  (add-hook 'xref-backend-functions #'capnp2--xref-backend nil t)
  (add-hook 'completion-at-point-functions #'capnp2-completion-at-point nil t)
  (add-hook 'kill-buffer-hook #'capnp2--flymake-cleanup nil t)
  (when (and (not (file-remote-p (or buffer-file-name default-directory)))
             (executable-find capnp2-program))
    (add-hook 'flymake-diagnostic-functions #'capnp2-flymake nil t)))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.capnp2?\\'" . capnp2-mode))

(provide 'capnp2-mode)
;;; capnp2-mode.el ends here
