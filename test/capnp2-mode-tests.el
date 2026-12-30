;;; capnp2-mode-tests.el --- ERT for capnp2-mode highlighting -*- lexical-binding: t; -*-

(require 'ert)
(require 'capnp2-mode)

(defun capnp2-mode-test-root ()
  "Return the repository root that contains `capnp2-mode.el'."
  (or (locate-dominating-file default-directory "capnp2-mode.el")
      (and load-file-name
           (locate-dominating-file load-file-name "capnp2-mode.el"))))

(defun capnp2-mode-test-spans (text)
  "Fontify TEXT in `capnp2-mode' and return (STRING FACE) spans."
  (with-temp-buffer
    (insert text)
    (capnp2-mode)
    (font-lock-ensure)
    (let (spans
          (p (point-min)))
      (while (< p (point-max))
        (let ((next (or (next-single-property-change p 'face) (point-max))))
          (push (list (buffer-substring-no-properties p next)
                      (get-text-property p 'face))
                spans)
          (setq p next)))
      (nreverse spans))))

(defun capnp2-mode-test-face (text needle)
  "Return the face at the start of NEEDLE in fontified TEXT."
  (with-temp-buffer
    (insert text)
    (capnp2-mode)
    (font-lock-ensure)
    (goto-char (point-max))
    (unless (search-backward needle (point-min) t)
      (error "Missing %s" needle))
    (get-text-property (point) 'face)))

(ert-deftest capnp2-mode-parent-and-locals ()
  (should (eq (get 'capnp2-mode 'derived-mode-parent) 'c-mode))
  (with-temp-buffer
    (capnp2-mode)
    (should (eq major-mode 'capnp2-mode))
    (should (derived-mode-p 'c-mode))
    (should (equal comment-start "# "))
    (should (equal comment-end ""))
    (should (eq indent-line-function 'c-indent-line))
    (should (equal c-basic-offset 2))
    (should (equal c-indentation-style "gnu"))
    (should (equal (char-syntax ?#) ?<))
    (should (equal (char-syntax ?\n) ?>))
    (should (equal (char-syntax ?\") ?\"))))

(ert-deftest capnp2-mode-auto-mode ()
  (should (eq (cdr (assoc "\\.capnp2\\'" auto-mode-alist)) 'capnp2-mode))
  (should (null (assoc "\\.capnp\\'" auto-mode-alist))))

(ert-deftest capnp2-mode-lists ()
  (should (equal capnp2-keywords
                 '("struct" "enum" "interface" "union" "import"
                   "using" "const" "annotation" "extends" "in"
                   "of" "on" "as" "with" "from" "fixed")))
  (should (= (length capnp2-keywords) 16))
  (should (equal capnp2-builtins
                 '("union" "group" "Void" "Bool" "Int8" "Int16"
                   "Int32" "Int64" "UInt8" "UInt16" "UInt32"
                   "UInt64" "Float32" "Float64" "Text" "Data"
                   "AnyPointer" "AnyStruct" "Capability" "List")))
  (should (= (length capnp2-builtins) 20))
  (should (equal capnp2-constants '("true" "false" "inf")))
  (should (equal capnp2-annotation-targets
                 '("file" "struct" "field" "union" "group" "enum"
                   "enumerant" "interface" "method" "param"
                   "annotation" "const" "*")))
  (should (= (length capnp2-annotation-targets) 13))
  (should (equal capnp2-comment-regexp "#.*$"))
  (should (equal capnp2-unique-id-regexp "@0x[0-9A-Fa-f]+\\b")))

(ert-deftest capnp2-mode-example-faces ()
  (let ((file (expand-file-name "examples/point.capnp2"
                                (capnp2-mode-test-root))))
    (with-temp-buffer
      (insert-file-contents file)
      (capnp2-mode)
      (font-lock-ensure)
      (dolist (pair '(("struct" . font-lock-keyword-face)
                      ("import" . font-lock-keyword-face)
                      ("annotation" . font-lock-keyword-face)
                      ("true" . font-lock-constant-face)
                      ("inf" . font-lock-constant-face)
                      ("Float64" . font-lock-type-face)
                      ("union" . font-lock-keyword-face)
                      ("interface" . font-lock-keyword-face)
                      ("extends" . font-lock-keyword-face)
                      ("field" . font-lock-variable-name-face)
                      ("$doc" . font-lock-preprocessor-face)
                      ("@0xa1b2c3d4e5f60718" . font-lock-constant-face)
                      ("mode:" . font-lock-comment-face)))
        (goto-char (point-min))
        (should (search-forward (car pair) nil t))
        (goto-char (match-beginning 0))
        (should (eq (get-text-property (point) 'face) (cdr pair))))
      (goto-char (point-min))
      (should (search-forward "3.14159" nil t))
      (goto-char (match-beginning 0))
      (should (eq (get-text-property (point) 'face) 'font-lock-constant-face))
      (should (null (get-text-property (1+ (point)) 'face))))))

(ert-deftest capnp2-mode-literal-faces ()
  (should (eq (capnp2-mode-test-face "nan" "nan") 'font-lock-variable-name-face))
  (should (eq (capnp2-mode-test-face "void" "void") 'font-lock-variable-name-face))
  (should (eq (capnp2-mode-test-face "Object" "Object") 'font-lock-variable-name-face))
  (should (eq (capnp2-mode-test-face "group" "group") 'font-lock-type-face))
  (should (eq (capnp2-mode-test-face "false" "false") 'font-lock-constant-face))
  (should (eq (capnp2-mode-test-face "fixed" "fixed") 'font-lock-keyword-face))
  (should (eq (capnp2-mode-test-face "bulk" "bulk") 'font-lock-variable-name-face))
  (should (eq (capnp2-mode-test-face "realtime" "realtime") 'font-lock-variable-name-face))
  (should (eq (capnp2-mode-test-face "AnyPointer" "AnyPointer") 'font-lock-type-face))
  (should (eq (capnp2-mode-test-face "AnyStruct" "AnyStruct") 'font-lock-type-face))
  (should (eq (capnp2-mode-test-face "Capability" "Capability") 'font-lock-type-face))
  (should (eq (capnp2-mode-test-face "method" "method") 'font-lock-variable-name-face))
  (should (null (capnp2-mode-test-face "*" "*")))
  (should (null (capnp2-mode-test-face "$foo" "$foo")))
  (should (null (capnp2-mode-test-face "$foo()" "$foo")))
  (should (eq (capnp2-mode-test-face "$foo(bar)" "$foo") 'font-lock-preprocessor-face))
  (should (eq (capnp2-mode-test-face "$foo(bar)" "bar") 'font-lock-variable-name-face))
  (should (eq (capnp2-mode-test-face "$doc(\"hello\")" "\"hello\"") 'font-lock-string-face))
  (should (null (capnp2-mode-test-face "10e2" "10e2")))
  (should (equal (capnp2-mode-test-spans "1.5e-3")
                 '(("1" font-lock-constant-face) (".5e-3" nil))))
  (should (equal (capnp2-mode-test-spans "@0")
                 '(("@" nil) ("0" font-lock-constant-face))))
  (should (equal (capnp2-mode-test-spans "@0xA")
                 '(("@0xA" font-lock-constant-face))))
  (should (equal (capnp2-mode-test-spans "# note")
                 '(("# " font-lock-comment-delimiter-face)
                   ("note" font-lock-comment-face))))
  (should (equal (capnp2-mode-test-spans "\"a string\"")
                 '(("\"a string\"" font-lock-string-face)))))

(ert-deftest capnp2-mode-example-indent-is-stable ()
  ;; `insert-file-contents' in a temp buffer marks the buffer modified
  ;; because undo is disabled there. Compare the text instead.
  (let* ((file (expand-file-name "examples/point.capnp2"
                                 (capnp2-mode-test-root)))
         (original (with-temp-buffer
                     (insert-file-contents file)
                     (buffer-string))))
    (with-temp-buffer
      (insert original)
      (capnp2-mode)
      (indent-region (point-min) (point-max))
      (should (equal (buffer-string) original)))))

(ert-deftest capnp2-mode-group-indent ()
  "Record how `c-indent-line' treats `:group' on Emacs 29.3."
  (with-temp-buffer
    (insert "struct Boxed {\n  point :group {\n    x @3 :Float64;\n    y @4 :Float64;\n  }\n}\nstruct After {\n  z @0 :Float64;\n}\n")
    (capnp2-mode)
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string)
                   "struct Boxed {\npoint :group {\n  x @3 :Float64;\n  y @4 :Float64;\n}\n}\n  struct After {\n    z @0 :Float64;\n  }\n"))))

(defconst capnp2-mode-test-hash-cases
  '(("# c\nstruct A {\nx @0 :UInt8;\n}\n"
     . "# c\nstruct A {\n  x @0 :UInt8;\n}\n")
    ("  # c\nstruct A {\nx @0 :UInt8;\n}\n"
     . "# c\nstruct A {\n  x @0 :UInt8;\n}\n")
    ("@0xbd1f89fa17369103;\n# c\nstruct A {\nx @0 :UInt8;\n}\n"
     . "@0xbd1f89fa17369103;\n# c\nstruct A {\n  x @0 :UInt8;\n}\n")
    ("struct A {\n# c\nx @0 :UInt8;\n}\n"
     . "struct A {\n  # c\n  x @0 :UInt8;\n}\n")
    ("struct A {\nx @0 :UInt8;\n}\n# c\nstruct B {\ny @0 :UInt8;\n}\n"
     . "struct A {\n  x @0 :UInt8;\n}\n  # c\n  struct B {\n  y @0 :UInt8;\n}\n")
    ("# a\n# b\nstruct A {\nx @0 :UInt8;\n}\n"
     . "# a\n# b\nstruct A {\n  x @0 :UInt8;\n}\n")
    ("struct A {\nx @0 :UInt8; # c\n}\n"
     . "struct A {\n  x @0 :UInt8; # c\n}\n")
    ("# see (note\nstruct A {\nx @0 :UInt8;\n}\n"
     . "# see (note\nstruct A {\n  x @0 :UInt8;\n}\n")
    ("struct A {\n# {\nx @0 :UInt8;\n}\n"
     . "struct A {\n  # {\n  x @0 :UInt8;\n}\n"))
  "Input and `indent-region' output for buffers with a # line.")

(ert-deftest capnp2-mode-hash-lines-indent ()
  (dolist (case capnp2-mode-test-hash-cases)
    (with-temp-buffer
      (insert (car case))
      (capnp2-mode)
      (indent-region (point-min) (point-max))
      (should (equal (buffer-string) (cdr case))))))

(ert-deftest capnp2-mode-hash-first-line-tab ()
  (dolist (first '("# note" "  # note"))
    (with-temp-buffer
      (insert first "\nstruct A {\nx @0 :UInt8;\n}\n")
      (capnp2-mode)
      (goto-char (point-min))
      (indent-for-tab-command)
      (forward-line 2)
      (indent-for-tab-command)
      (should (equal (buffer-string) "# note\nstruct A {\n  x @0 :UInt8;\n}\n")))))

(ert-deftest capnp2-mode-hash-line-is-comment ()
  (with-temp-buffer
    (insert "# see (note\nstruct A {\n#include x\nx @0 :UInt8;\n}\n")
    (capnp2-mode)
    (goto-char (point-min))
    (while (re-search-forward "^#" nil t)
      (should-not (assq 'cpp-macro (save-excursion (c-guess-basic-syntax))))
      (should (nth 4 (syntax-ppss (point)))))
    (goto-char (point-min))
    (search-forward "(")
    (should (null (get-text-property (1- (point)) 'syntax-table)))))

(ert-deftest capnp2-mode-visit-hash-first-file ()
  (let ((file (make-temp-file "capnp2-hash" nil ".capnp2"
                              "# note\nstruct A {\nx @0 :UInt8;\n}\n")))
    (unwind-protect
        (with-current-buffer (find-file-noselect file)
          (unwind-protect
              (progn
                (should (eq major-mode 'capnp2-mode))
                (should-not (buffer-modified-p))
                (indent-region (point-min) (point-max))
                (should (equal (buffer-string)
                               "# note\nstruct A {\n  x @0 :UInt8;\n}\n")))
            (set-buffer-modified-p nil)
            (kill-buffer)))
      (delete-file file))))

(ert-deftest capnp2-mode-narrowed-unclosed-quote-comment ()
  (with-temp-buffer
    (insert "# top (unbalanced\n# \"unclosed\nstruct A {\nx @0 :UInt8;\n}\n")
    (goto-char (point-min))
    (search-forward "struct A")
    (let ((beg (line-beginning-position))
          (end (point-max)))
      (narrow-to-region beg end)
      (capnp2-mode)
      (should (= (point-min) beg))
      (should (= (point-max) end))
      (widen)
      (goto-char (point-min))
      (search-forward "(")
      (should (null (get-text-property (1- (point)) 'syntax-table)))
      (indent-region (point-min) (point-max))
      (should (equal (buffer-string)
                     "# top (unbalanced\n# \"unclosed\nstruct A {\n  x @0 :UInt8;\n}\n"))))
  (with-temp-buffer
    (insert "# top (unbalanced\n# \"unclosed\nstruct A {\n  x @0 :UInt8;\n}\n")
    (capnp2-mode)
    (goto-char (point-min))
    (search-forward "struct A")
    (narrow-to-region (line-beginning-position) (point-max))
    (goto-char (point-min))
    (forward-line 1)
    (insert "  # edit inside narrowed region\n")
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string)
                   "struct A {\n  # edit inside narrowed region\n  x @0 :UInt8;\n}\n")))
  (with-temp-buffer
    (insert "# \"unclosed\nstruct A {\nx @0 :UInt8;\n}\n")
    (narrow-to-region 13 (point-max))
    (setq buffer-read-only t)
    (set-buffer-modified-p nil)
    (capnp2-mode)
    (should-not (buffer-modified-p))
    (should-not (symbol-value 'c-in-after-change-fontification))
    (widen)
    (should (null (get-text-property 3 'syntax-table)))))

(ert-deftest capnp2-mode-visits-capnp2-file ()
  (let ((file (expand-file-name "examples/point.capnp2"
                                (capnp2-mode-test-root))))
    (find-file file)
    (unwind-protect
        (should (eq major-mode 'capnp2-mode))
      (kill-buffer))))

(provide 'capnp2-mode-tests)
;;; capnp2-mode-tests.el ends here
