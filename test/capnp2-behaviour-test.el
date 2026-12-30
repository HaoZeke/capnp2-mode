;;; capnp2-behaviour-test.el --- Black-box behaviour tests for capnp2-mode -*- lexical-binding: t; -*-

;;; Commentary:

;; Tests of capnp2-mode through its user-visible behaviour only: faces,
;; `syntax-ppss', indentation, comment commands, imenu, defun motion, xref
;; and completion.  From the repository root:
;;
;;   `emacs -Q --batch -L . -L test -l test/capnp2-behaviour-test.el
;;    -f ert-run-tests-batch-and-exit'
;;
;; Tags: font-lock, syntax, indent, comment, nav, contract.
;;
;; Face probes resolve each face through its :inherit chain to the
;; built-in font-lock faces.  A probe fails when the face is in a wrong
;; category for the construct (a keyword face on a field named `on', a
;; comment face on code) or when a construct that must be highlighted is
;; not; any other face is accepted.  The fixtures in behaviour/ compile
;; with capnp 1.4.0.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'subr-x)
(require 'imenu)
(require 'xref)
(require 'newcomment)
(require 'capnp2-mode)

(defconst capnp2-behaviour--fixtures
  (expand-file-name "behaviour" (file-name-directory (or load-file-name buffer-file-name)))
  "Directory of the test fixtures.")

;;;; Helpers

(defmacro capnp2-behaviour--with-text (text &rest body)
  "Run BODY in a `capnp2-mode' buffer holding TEXT, point at start."
  (declare (indent 1) (debug t))
  `(with-temp-buffer
     (insert ,text)
     (capnp2-mode)
     (setq-local indent-tabs-mode nil)
     (goto-char (point-min))
     ,@body))

(defmacro capnp2-behaviour--with-fontified (text &rest body)
  "Run BODY in a fontified `capnp2-mode' buffer holding TEXT."
  (declare (indent 1) (debug t))
  `(capnp2-behaviour--with-text ,text
     (font-lock-ensure)
     ,@body))

(defun capnp2-behaviour--fixture (name)
  "Return the contents of fixture NAME."
  (with-temp-buffer
    (insert-file-contents (expand-file-name name capnp2-behaviour--fixtures))
    (buffer-string)))

(defun capnp2-behaviour--pos (re &optional nth)
  "Return the start of group 1 of the NTH (default 1) match of RE."
  (save-excursion
    (goto-char (point-min))
    (unless (re-search-forward re nil t (or nth 1))
      (error "Probe regexp not found: %s" re))
    (match-beginning 1)))

(defun capnp2-behaviour--goto (re)
  "Move point to the start of group 1 of the first match of RE."
  (goto-char (capnp2-behaviour--pos re)))

(defun capnp2-behaviour--line-at (pos)
  "Return the text of the line at POS."
  (save-excursion
    (goto-char pos)
    (buffer-substring-no-properties (line-beginning-position) (line-end-position))))

;;;; Faces

(defun capnp2-behaviour--faces (pos)
  "Return the faces at POS and every face they inherit from."
  (let ((todo (cl-remove-if-not
               (lambda (f) (and f (symbolp f) (not (keywordp f))))
               (append (ensure-list (get-text-property pos 'face))
                       (ensure-list (get-text-property pos 'font-lock-face)))))
        out)
    (while todo
      (let ((f (pop todo)))
        (when (and (facep f) (not (memq f out)))
          (push f out)
          (let ((inh (face-attribute f :inherit nil nil)))
            (unless (memq inh '(unspecified nil))
              (setq todo (append (ensure-list inh) todo)))))))
    out))

(defun capnp2-behaviour--fl (names)
  "Map short NAMES such as `keyword' to font-lock face symbols."
  (mapcan (lambda (n)
            (if (eq n 'comment)
                (list 'font-lock-comment-face 'font-lock-comment-delimiter-face)
              (list (intern (format "font-lock-%s-face" n)))))
          names))

(defconst capnp2-behaviour--classes
  '((keyword (comment string) t)
    (field (keyword comment string type) nil)
    (decl-name (keyword comment string) t)
    (method (keyword comment string type) nil)
    (enumerant (keyword comment string type) nil)
    (const-name (keyword comment string type) nil)
    (other (keyword comment string) nil)
    (builtin-type (comment string) t)
    (target (comment string) nil)
    (literal (comment string type) nil)
    (binary (keyword comment) t)
    (code (comment string) nil))
  "Face classes: (CLASS FORBIDDEN-FACES MUST-BE-HIGHLIGHTED).")

(defconst capnp2-behaviour--required
  '((string string doc) (comment comment doc))
  "Classes whose probes must carry one of the listed faces.")

(defun capnp2-behaviour--check (class pos label)
  "Return a failure string for the face at POS of CLASS, or nil.
LABEL describes the probe."
  (let* ((faces (capnp2-behaviour--faces pos))
         (desc (format "%s at %S got %S" class label faces))
         (req (cdr (assq class capnp2-behaviour--required)))
         (spec (cdr (assq class capnp2-behaviour--classes))))
    (cond
     (req (unless (cl-intersection faces (capnp2-behaviour--fl req))
            (concat "WRONG: " desc)))
     ((cl-intersection faces (capnp2-behaviour--fl (car spec)))
      (concat "FORBIDDEN: " desc))
     ((and (null faces) (cadr spec)) (concat "UNHIGHLIGHTED: " desc)))))

(defmacro capnp2-behaviour-deffaces (name class &rest probes)
  "Define test NAME checking face CLASS at each regexp in PROBES.
Each probe is matched in highlight.capnp; group 1 marks the token."
  (declare (indent 2))
  `(ert-deftest ,name ()
     ,(format "Faces of class `%s' in highlight.capnp." class)
     :tags '(font-lock)
     (capnp2-behaviour--with-fontified (capnp2-behaviour--fixture "highlight.capnp")
       (let ((failures (delq nil (mapcar (lambda (re)
                                           (capnp2-behaviour--check
                                            ',class (capnp2-behaviour--pos re) re))
                                         ',probes))))
         (when failures (ert-fail (string-join failures "\n")))))))

(capnp2-behaviour-deffaces capnp2-behaviour-face-keywords keyword
  "^\\(using\\) Cxx" "= \\(import\\) \"/capnp" "^\\(annotation\\) label"
  "^\\(const\\) answer" "^\\(struct\\) Map" "^  \\(struct\\) Entry" "^\\(enum\\) Color"
  "^\\(interface\\) Base" "kind :\\(union\\)" "detail :\\(group\\)"
  "Service \\(extends\\)(Base)" "= \\(embed\\) \"" "^\\(const\\) greeting")

(capnp2-behaviour-deffaces capnp2-behaviour-face-keyword-named-fields field
  "^  \\(on\\) @0" "^  \\(from\\) @1" "^  \\(in\\) @2" "^  \\(as\\) @3"
  "^  \\(of\\) @4" "^  \\(with\\) @5" "^  \\(fixed\\) @6" "^  \\(structure\\) @7"
  "^  \\(interfaceName\\) @9")

(capnp2-behaviour-deffaces capnp2-behaviour-face-declared-names decl-name
  "^struct \\(Map\\)" "^struct \\(Keywordish\\)" "^struct \\(Everything\\)"
  "^  struct \\(Entry\\)" "^enum \\(Color\\)" "^interface \\(Service\\)"
  "^interface \\(Base\\)")

(capnp2-behaviour-deffaces capnp2-behaviour-face-fields field
  "^  \\(id\\) @0 :UInt64" "^  \\(name\\) @1 :Text" "^    \\(none\\) @10"
  "^      \\(x\\) @12" "^  \\(kind\\) :union" "^    \\(detail\\) :group"
  "^    \\(key\\) @0" "^  \\(bool\\) @15"
  "(\\(id\\) :UInt64, verbose" "\\(verbose\\) :Bool = false" "(\\(result\\) :Everything"
  "(\\(chunk\\) :Data" "(\\(value\\) :T)" "(\\(box\\) :Map")

(capnp2-behaviour-deffaces capnp2-behaviour-face-methods method
  "^  \\(ping\\) @0" "^  \\(get\\) @0" "^  \\(upload\\) @1" "^  \\(wrap\\) @2")

(capnp2-behaviour-deffaces capnp2-behaviour-face-enumerants enumerant
  "^  \\(red\\) @0" "^  \\(green\\) @1" "^  \\(blue\\) @2")

(capnp2-behaviour-deffaces capnp2-behaviour-face-constants const-name
  "^const \\(answer\\)" "^const \\(names\\)" "^const \\(blob\\)" "^const \\(raw\\)")

(capnp2-behaviour-deffaces capnp2-behaviour-face-names other
  "^using \\(Cxx\\) =" "^using \\(Imported\\) =" "^using \\(ImportedPoint\\) ="
  "^annotation \\(label\\)" "^annotation \\(flag\\)"
  ":List(\\(Entry\\))" "point @8 :\\(ImportedPoint\\)" "color @9 :\\(Color\\)"
  "-> (result :\\(Everything\\))" "map @7 :\\(Map\\)(" "= Imported\\.\\(Point\\)"
  "struct Map(\\(Key\\), Value)" "struct Map(Key, \\(Value\\))" "key @0 :\\(Key\\)"
  "\\[\\(T\\)\\] (value"
  "on @\\(0\\)" "count @\\(11\\)" "blue @\\(2\\)" "upload @\\(1\\)" "^@\\(0xd1e2f3a4b5c6d7e8\\)"
  "^\\$\\(Cxx\\)\\.namespace" "^\\$Cxx\\.\\(namespace\\)" "Keywordish \\$\\(label\\)"
  "Everything \\$\\(flag\\)" "UInt64 \\$\\(label\\)" "green @1 \\$\\(label\\)"
  "= \\(42\\);" "= -\\(17\\);" "= \\(0x1F\\);" "= \\(017\\);" "zero :UInt8 = \\(0\\);"
  "= \\(1\\.5\\);" "= \\(1e10\\);" "= \\(1\\.5e-3\\);" "= \\(1\\.\\);"
  "flags @2 :UInt32 = \\(0x0f\\)" "(x = \\(1\\.0\\)" "y = -\\(2\\.5\\)")

(capnp2-behaviour-deffaces capnp2-behaviour-face-builtin-types builtin-type
  "id @0 :\\(UInt64\\)" "name @1 :\\(Text\\)" ":\\(AnyList\\);" ":\\(AnyStruct\\);"
  ":\\(Capability\\);" ":\\(AnyPointer\\);" ":\\(List\\)(Entry)" "none @10 :\\(Void\\)"
  "x @12 :\\(Float32\\)" "bytes @14 :\\(Data\\)" "bool @15 :\\(Bool\\)"
  "i8 @16 :\\(Int8\\)" "u16 @17 :\\(UInt16\\)" "ratio :\\(Float64\\)" "answer :\\(Int32\\)"
  "Map(Text, \\(Data\\))")

(capnp2-behaviour-deffaces capnp2-behaviour-face-targets target
  "label(\\(struct\\), field" "struct, \\(field\\), enumerant"
  "field, \\(enumerant\\), method" "enumerant, \\(method\\))"
  "-> \\(stream\\);" "\\(->\\) (result" "\\(->\\) stream")

(capnp2-behaviour-deffaces capnp2-behaviour-face-literals literal
  "= \\(true\\);" "= \\(false\\);" "= \\(inf\\);" "= \\(nan\\);" "= \\(void\\);")

(capnp2-behaviour-deffaces capnp2-behaviour-face-strings string
  "namespace(\\(\"\\)probe" "\\(\"hello\\)" "hello \\(#\\) not" "\\(#\\) still a string"
  "\\\\\"\\(hi\\)" "= \\(\"default\"\\)" "embed \\(\"highlight\\)" "^  \\(\"alpha\"\\)"
  "\\(\"types\\.capnp\"\\)" "backtick \\(#\\) string" "with \\(\"\\)quotes")

(capnp2-behaviour-deffaces capnp2-behaviour-face-hex-binary binary
  "0x\"\\(de\\) ad")

(capnp2-behaviour-deffaces capnp2-behaviour-face-comments comment
  "^# \\(Highlighting\\) probe" "Valid \\(Cap\\)'n" "# \\(Fields\\) named"
  "^\\(#\\) Highlighting")

(capnp2-behaviour-deffaces capnp2-behaviour-face-code-after-strings code
  "a comment\"\\(;\\)" "string\"\\(;\\)" "^  \\(;\\)$" "^const \\(embedded\\)")

(ert-deftest capnp2-behaviour-face-token-uniformity ()
  "Identifiers and numbers are highlighted as whole tokens."
  :tags '(font-lock)
  (capnp2-behaviour--with-fontified (capnp2-behaviour--fixture "highlight.capnp")
    (dolist (probe '(("^  \\(field2\\) @8" . 5) ("^  \\(structure\\) @7" . 6)
                     ("^  \\(interfaceName\\) @9" . 9) ("= \\(0x1F\\);" . 3)
                     ("= \\(1\\.5e-3\\);" . 5) ("^  \\(anyList\\) @3" . 4)))
      (let ((pos (capnp2-behaviour--pos (car probe))))
        (should (equal (list (car probe) (capnp2-behaviour--faces pos))
                       (list (car probe) (capnp2-behaviour--faces (+ pos (cdr probe))))))))))

;;;; Syntax

(defun capnp2-behaviour--state (re)
  "Return (DEPTH IN-STRING IN-COMMENT) of `syntax-ppss' at group 1 of RE."
  (let ((s (save-excursion (syntax-ppss (capnp2-behaviour--pos re)))))
    (list (car s) (and (nth 3 s) t) (and (nth 4 s) t))))

(defmacro capnp2-behaviour-defsyntax (name doc text &rest probes)
  "Define test NAME with docstring DOC on buffer TEXT.
Each of PROBES is (REGEXP DEPTH IN-STRING IN-COMMENT); a probe whose
state is code must also carry no comment or string face."
  (declare (indent 2) (doc-string 2))
  `(ert-deftest ,name ()
     ,doc
     :tags '(syntax)
     (capnp2-behaviour--with-fontified ,text
       (dolist (p ',probes)
         (should (equal (cons (car p) (capnp2-behaviour--state (car p))) p))
         (unless (or (nth 2 p) (nth 3 p))
           (should-not (capnp2-behaviour--check 'code (capnp2-behaviour--pos (car p))
                                                (car p))))))))

(capnp2-behaviour-defsyntax capnp2-behaviour-syntax-comment-backslash
  "A comment ending in a backslash still ends at the newline."
  "struct A {\n  # ends with a backslash \\\n  b @0 :Text;\n}\nstruct B {}\n"
  ("^  \\(b\\) @0" 1 nil nil) ("^\\(struct\\) B" 0 nil nil))

(capnp2-behaviour-defsyntax capnp2-behaviour-syntax-comment-quote-and-brace
  "Quotes, apostrophes and braces in comments are inert."
  "# don't panic\nstruct A {\n  # an \"open quote and a { brace\n  s @0 :Text = \"x\";\n}\nstruct B {}\n"
  ("^\\(struct\\) A" 0 nil nil) ("^  \\(s\\) @0" 1 nil nil) ("^\\(struct\\) B" 0 nil nil))

(capnp2-behaviour-defsyntax capnp2-behaviour-syntax-unterminated-string
  "An unterminated string ends at the newline, as in the capnp lexer."
  "struct A {\n  s @0 :Text = \"abc;\n  t @1 :Text;\n}\nstruct B {}\n"
  ("^  \\(t\\) @1" 1 nil nil) ("^\\(struct\\) B" 0 nil nil))

(capnp2-behaviour-defsyntax capnp2-behaviour-syntax-apostrophe
  "An apostrophe in code or in a string starts no string."
  "struct A {\n  s @0 :Text = 'x;\n  t @1 :Text = \"it's\";\n  u @2 :Text;\n}\n"
  ("^  \\(t\\) @1" 1 nil nil) ("^  \\(u\\) @2" 1 nil nil))

(capnp2-behaviour-defsyntax capnp2-behaviour-syntax-string-escapes
  "Escaped quotes stay inside the string; `#' in a string is not a comment."
  "const a :Text = \"q \\\" # x\";\nconst b :Text = \"y\";\n"
  ("\\(#\\) x" 0 t nil) ("^\\(const\\) b" 0 nil nil))

(capnp2-behaviour-defsyntax capnp2-behaviour-syntax-backtick
  "A backtick string runs to the end of its line, hiding `#', quotes and braces."
  "struct A {\n  t @0 :Text = `open { brace # \"q\n    ;\n  u @1 :Text;\n}\nstruct B {}\n"
  ("open \\({\\)" 1 t nil) ("brace \\(#\\)" 1 t nil)
  ("^  \\(u\\) @1" 1 nil nil) ("^\\(struct\\) B" 0 nil nil))

(capnp2-behaviour-defsyntax capnp2-behaviour-syntax-hex-binary
  "A hex binary literal ends at its closing quote."
  "const b :Data = 0x\"de ad\";\nconst c :Text = \"q\";\n"
  ("^\\(const\\) c" 0 nil nil))

(ert-deftest capnp2-behaviour-syntax-symbols ()
  "Underscore and digits are symbol constituents."
  :tags '(syntax)
  (capnp2-behaviour--with-text "struct my_name2 {}\nstructure\n"
    (capnp2-behaviour--goto "\\(my_name2\\)")
    (should (equal (thing-at-point 'symbol t) "my_name2"))
    (capnp2-behaviour--goto "\\(structure\\)")
    (should (equal (thing-at-point 'symbol t) "structure"))))

;;;; Indentation

(defconst capnp2-behaviour--canonical
  "@0xd1e2f3a4b5c6d7e9;
# File comment.

using Cxx = import \"/capnp/c++.capnp\";

struct A {
  # Comment inside a struct.
  b @0 :Text;
  c :union {
    d @1 :Void;
    e :group {
      f @2 :Int32;
    }
  }

  struct Inner {
    g @0 :Bool;
  }
  h @3 :List(Inner) = [
      (g = true),
      (g = false)
  ];
}

enum E {
  x @0;
  y @1;
}

interface I {
  get @0 (id :UInt64, opts :Text)
      -> (rec :Text);
  put @1 (rec :Text,
          overwrite :Bool)
      -> ();
}

const v :List(Int32) = [
    1,
    2
];
"
  "Schema in the layout of the Cap'n Proto sources; valid capnp 1.4.0.")

(defun capnp2-behaviour--strip (text)
  "Return TEXT without leading whitespace on any line."
  (replace-regexp-in-string "^[ \t]+" "" text))

(defun capnp2-behaviour--reindent (text)
  "Return TEXT after `indent-region' in `capnp2-mode'."
  (capnp2-behaviour--with-text text
    (indent-region (point-min) (point-max))
    (buffer-substring-no-properties (point-min) (point-max))))

(defun capnp2-behaviour--diff (expected actual)
  "Return the lines that differ between EXPECTED and ACTUAL as (WANT GOT) pairs."
  (cl-loop for e in (split-string expected "\n")
           for a in (split-string actual "\n")
           unless (string= e a) collect (list e a)))

(ert-deftest capnp2-behaviour-indent-canonical ()
  "The canonical schema is restored after stripping and left unchanged."
  :tags '(indent)
  (let ((text capnp2-behaviour--canonical))
    (should (equal (capnp2-behaviour--diff text (capnp2-behaviour--reindent
                                                 (capnp2-behaviour--strip text)))
                   nil))
    (should (equal (capnp2-behaviour--diff text (capnp2-behaviour--reindent text)) nil))))

(ert-deftest capnp2-behaviour-indent-offsets ()
  "`capnp2-indent-offset' sets the step; `capnp2-indent-list-offset' the value step."
  :tags '(indent contract)
  (let ((capnp2-indent-offset 4))
    (should (equal (capnp2-behaviour--reindent "struct A {\nb :group {\nc @0 :Text;\n}\n}\n")
                   "struct A {\n    b :group {\n        c @0 :Text;\n    }\n}\n")))
  (let ((capnp2-indent-list-offset 2))
    (should (equal (capnp2-behaviour--reindent "const v :List(Int32) = [\n1,\n2\n];\n")
                   "const v :List(Int32) = [\n  1,\n  2\n];\n"))))

(ert-deftest capnp2-behaviour-indent-incomplete ()
  "Incomplete input indents by the open blocks and signals nothing."
  :tags '(indent)
  (should (equal (capnp2-behaviour--reindent
                  "struct A {\nb @0 :Text;\nstruct B {\nc @0 :Int32;\nd")
                 "struct A {\n  b @0 :Text;\n  struct B {\n    c @0 :Int32;\n    d"))
  (dolist (text '("struct A {\nget @0 (a :Text,\n" "}\n}\nstruct C {\nx @0 :Text;\n}\n)\n]\n"
                  "const a :Text = \"open\nstruct B {\nx @0 :Text;\n}\n" ""))
    (capnp2-behaviour--reindent text)))

(ert-deftest capnp2-behaviour-indent-idempotent ()
  "Indenting twice changes nothing, and correct text is not modified."
  :tags '(indent)
  (let* ((i 0)
         (messy (mapconcat (lambda (l) (setq i (1+ i)) (concat (make-string (% (* i 7) 5) ?\s) l))
                           (split-string (capnp2-behaviour--strip capnp2-behaviour--canonical)
                                         "\n")
                           "\n"))
         (once (capnp2-behaviour--reindent messy)))
    (should (equal once (capnp2-behaviour--reindent once)))
    (capnp2-behaviour--with-text once
      (set-buffer-modified-p nil)
      (indent-region (point-min) (point-max))
      (should-not (buffer-modified-p)))))

(ert-deftest capnp2-behaviour-indent-narrowing ()
  "Indenting a line while narrowed gives the widened result."
  :tags '(indent)
  (let ((expected capnp2-behaviour--canonical) bad)
    (capnp2-behaviour--with-text expected
      (dotimes (k (count-lines (point-min) (point-max)))
        (dolist (narrow '(line rest))
          (goto-char (point-min))
          (forward-line k)
          (unless (looking-at-p "[ \t]*$")
            (let ((bol (line-beginning-position)))
              (delete-horizontal-space)
              (save-restriction
                (narrow-to-region bol (if (eq narrow 'line) (line-end-position) (point-max)))
                (indent-according-to-mode))
              (unless (string= (buffer-string) expected)
                (push (list narrow (1+ k) (capnp2-behaviour--line-at bol)) bad)
                (erase-buffer)
                (insert expected)))))))
    (should (equal bad nil))))

(ert-deftest capnp2-behaviour-indent-point ()
  "Indenting keeps point on its text; indenting again is harmless."
  :tags '(indent)
  (capnp2-behaviour--with-text "struct A {\nbb @0 :Text;\n}\n"
    (capnp2-behaviour--goto "bb \\(@\\)")
    (indent-according-to-mode)
    (should (looking-at-p "@0 :Text"))
    (indent-according-to-mode)
    (beginning-of-line)
    (indent-according-to-mode)
    (should (= (current-column) 2))))

(ert-deftest capnp2-behaviour-indent-electric ()
  "Typing `}' re-indents it; RET indents the new line."
  :tags '(indent)
  (capnp2-behaviour--with-text "struct A {\n  b @0 :Text;\n    "
    (electric-indent-local-mode 1)
    (switch-to-buffer (current-buffer))
    (goto-char (point-max))
    (execute-kbd-macro "}")
    (should (equal (buffer-string) "struct A {\n  b @0 :Text;\n}")))
  (capnp2-behaviour--with-text "struct A {"
    (electric-indent-local-mode 1)
    (switch-to-buffer (current-buffer))
    (goto-char (point-max))
    (execute-kbd-macro (kbd "RET"))
    (should (= (current-column) 2))))

(ert-deftest capnp2-behaviour-indent-read-only ()
  "Correct read-only text indents silently; wrong text signals read-only."
  :tags '(indent)
  (capnp2-behaviour--with-text capnp2-behaviour--canonical
    (setq buffer-read-only t)
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string) capnp2-behaviour--canonical)))
  (capnp2-behaviour--with-text "struct A {\nb @0 :Text;\n}\n"
    (setq buffer-read-only t)
    (forward-line 1)
    (should-error (indent-for-tab-command) :type 'buffer-read-only)
    (should (equal (buffer-string) "struct A {\nb @0 :Text;\n}\n"))))

;;;; Comments

(ert-deftest capnp2-behaviour-comment-dwim ()
  "`comment-dwim' comments and uncomments a region, and adds a trailing `#'."
  :tags '(comment)
  (let ((text "struct A {\n  b @0 :Text;\n  c @1 :Text;\n}\n"))
    (capnp2-behaviour--with-text text
      (transient-mark-mode 1)
      (dolist (want '("\\`struct A {\n  # ?b @0 :Text;\n  # ?c @1 :Text;\n}\n\\'" nil))
        (goto-char (point-min))
        (forward-line 1)
        (push-mark (point) t t)
        (forward-line 2)
        (comment-dwim nil)
        (if want
            (should (string-match-p want (buffer-string)))
          (should (equal (buffer-string) text))))
      (deactivate-mark)
      (goto-char (point-min))
      (forward-line 1)
      (comment-dwim nil)
      (should (string-match-p "^  b @0 :Text; +# ?$" (buffer-string))))))

(ert-deftest capnp2-behaviour-comment-fill-paragraph ()
  "`fill-paragraph' fills one `#' comment paragraph and nothing else."
  :tags '(comment)
  (let* ((para (concat "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu"
                       " xi omicron pi rho sigma tau upsilon phi chi psi omega."))
         (text (concat "struct A {\n  # " para
                       "\n  #\n  # Second paragraph stays separate.\n  b @0 :Text;\n}\n")))
    (capnp2-behaviour--with-text text
      (setq fill-column 40)
      (capnp2-behaviour--goto "\\(gamma\\)")
      (fill-paragraph)
      (let* ((lines (split-string (buffer-string) "\n"))
             (filled (cl-loop for l in (cdr lines)
                              while (string-match "\\`  # \\(\\S-.*\\)\\'" l)
                              collect l)))
        (should (> (length filled) 2))
        (dolist (l filled) (should (<= (length l) 40)))
        (should (equal (string-join (mapcar (lambda (l) (substring l 4)) filled) " ") para))
        (should (equal (nthcdr (1+ (length filled)) lines)
                       '("  #" "  # Second paragraph stays separate." "  b @0 :Text;" "}" "")))))))

;;;; Navigation

(defmacro capnp2-behaviour--with-main (&rest body)
  "Run BODY in a buffer visiting the xref-main.capnp fixture."
  (declare (indent 0) (debug t))
  `(let ((buf (find-file-noselect (expand-file-name "xref-main.capnp"
                                                    capnp2-behaviour--fixtures))))
     (unwind-protect
         (with-current-buffer buf
           (unless (derived-mode-p 'capnp2-mode) (capnp2-mode))
           (setq-local capnp2-import-path
                       (list (expand-file-name "include" capnp2-behaviour--fixtures)))
           (goto-char (point-min))
           ,@body)
       (dolist (b (buffer-list))
         (when (and (buffer-file-name b)
                    (string-prefix-p capnp2-behaviour--fixtures (buffer-file-name b)))
           (kill-buffer b))))))

(defun capnp2-behaviour--imenu-leaves (alist &optional path)
  "Return a list of (PATH . POS), one per leaf of imenu ALIST below PATH."
  (cl-loop for e in alist
           if (imenu--subalist-p e)
           append (capnp2-behaviour--imenu-leaves (cdr e) (append path (list (car e))))
           else if (not (equal (car e) "*Rescan*"))
           collect (cons (append path (list (car e)))
                         (let ((p (cdr e)))
                           (cond ((overlayp p) (overlay-start p))
                                 ((and (consp p) (not (markerp p))) (car p))
                                 (t p))))))

(ert-deftest capnp2-behaviour-imenu ()
  "Imenu lists declarations, nested ones under their parent."
  :tags '(nav)
  (capnp2-behaviour--with-main
    (let* ((leaves (capnp2-behaviour--imenu-leaves (imenu--make-index-alist t)))
           (paths (lambda (line)
                    (cl-loop for l in leaves
                             when (and (number-or-marker-p (cdr l))
                                       (string= (capnp2-behaviour--line-at (cdr l)) line))
                             collect (string-join (car l) "/")))))
      (dolist (line '("struct Outer {" "struct Second {" "interface Svc {"
                      "const defaultSecond :Second = ();" "annotation note(struct) :Text;"
                      "using Types = import \"types.capnp\";"))
        (should (funcall paths line)))
      (dolist (line '("  struct Inner {" "  enum Kind {"))
        (should (cl-some (lambda (p) (string-match-p "Outer" p)) (funcall paths line)))))))

(ert-deftest capnp2-behaviour-defun-navigation ()
  "Defun motion moves over declarations; `add-log' names nested ones."
  :tags '(nav)
  (capnp2-behaviour--with-main
    (capnp2-behaviour--goto "^  \\(first\\) @0")
    (beginning-of-defun)
    (should (looking-at-p "struct Second {"))
    (capnp2-behaviour--goto "^  \\(first\\) @0")
    (end-of-defun)
    (should (string-match-p "\\`}\n?\\'"
                            (buffer-substring (capnp2-behaviour--pos "^\\(}\\)\n\ninterface Svc")
                                              (point))))
    (capnp2-behaviour--goto "^  \\(lookup\\) @0")
    (beginning-of-defun)
    (should (looking-at-p "interface Svc"))
    (capnp2-behaviour--goto "^    \\(depth\\) @0")
    (beginning-of-defun)
    (should (looking-at-p "\\(  struct Inner\\|struct Outer\\) {"))
    (capnp2-behaviour--goto "^    \\(depth\\) @0")
    (should (string-match-p "Inner" (or (funcall add-log-current-defun-function) "")))))

(defun capnp2-behaviour--definitions (re)
  "Return (FILE . LINE) for each xref definition of the identifier at RE."
  (capnp2-behaviour--goto re)
  (let* ((backend (xref-find-backend))
         (id (xref-backend-identifier-at-point backend)))
    (mapcar (lambda (item)
              (let ((m (xref-location-marker (xref-item-location item))))
                (with-current-buffer (marker-buffer m)
                  (cons (file-name-nondirectory (buffer-file-name))
                        (capnp2-behaviour--line-at m)))))
            (xref-backend-definitions backend id))))

(ert-deftest capnp2-behaviour-xref ()
  "Definitions of local, qualified and imported type references."
  :tags '(nav)
  (capnp2-behaviour--with-main
    (dolist (probe '(("inner @0 :\\(Inner\\)" "xref-main.capnp" . "  struct Inner {")
                     ("local @1 :Outer\\.\\(Inner\\)" "xref-main.capnp" . "  struct Inner {")
                     ("first @0 :\\(Outer\\)" "xref-main.capnp" . "struct Outer {")
                     ("where @2 :Types\\.\\(Point\\)" "types.capnp" . "struct Point {")
                     ("shape @3 :Types\\.\\(Shape\\)" "types.capnp" . "enum Shape {")
                     ("shared @4 :\\(Shared\\)" "shared.capnp" . "struct Shared {")))
      (should (equal (list (car probe)
                           (car (member (cdr probe)
                                        (capnp2-behaviour--definitions (car probe)))))
                     (list (car probe) (cdr probe)))))))

(defun capnp2-behaviour--completions (text)
  "Return the completion candidates at the end of a buffer holding TEXT."
  (capnp2-behaviour--with-text text
    (setq-local capnp2-import-path
                (list (expand-file-name "include" capnp2-behaviour--fixtures)))
    (setq default-directory (file-name-as-directory capnp2-behaviour--fixtures))
    (goto-char (point-max))
    (let (res)
      (run-hook-wrapped 'completion-at-point-functions
                        (lambda (f) (setq res (ignore-errors (funcall f)))))
      (when res
        (pcase-let ((`(,start ,end ,table . ,props) res))
          (all-completions (buffer-substring-no-properties start end) table
                           (plist-get props :predicate)))))))

(ert-deftest capnp2-behaviour-completion ()
  "`completion-at-point' offers keywords, builtin, local and imported names."
  :tags '(nav)
  (let ((base (capnp2-behaviour--fixture "xref-main.capnp")))
    (dolist (probe '(("struct T {\n  a @0 :Ou" "Outer") ("struct T {\n  a @0 :Se" "Second")
                     ("struct T {\n  a @0 :Int" "Int32" "Int64")
                     ("struct T {\n  a @0 :AnyL" "AnyList") ("str" "struct")
                     ("struct T {\n  a @0 :Types.Po" "Point")))
      (let ((got (capnp2-behaviour--completions (concat base (car probe)))))
        (dolist (want (cdr probe))
          (should (equal (list (car probe) want) (list (car probe) (car (member want got))))))))))

;;;; Contract

(ert-deftest capnp2-behaviour-contract ()
  "The mode derives from `prog-mode' and is chosen for .capnp files."
  :tags '(contract)
  (with-temp-buffer
    (capnp2-mode)
    (should (derived-mode-p 'prog-mode))
    (should (equal comment-start "# ")))
  (should (eq (assoc-default "/tmp/x.capnp" auto-mode-alist #'string-match) 'capnp2-mode)))

;;; capnp2-behaviour-test.el ends here
