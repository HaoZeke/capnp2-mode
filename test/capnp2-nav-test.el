;;; capnp2-nav-test.el --- Tests for capnp2-mode navigation -*- lexical-binding: t; -*-

;;; Commentary:

;; Run with:
;;   emacs -Q --batch -L . -l test/capnp2-nav-test.el -f ert-run-tests-batch-and-exit
;; The capnp tests run only when $CAPNP or capnp on `exec-path' names the program.

;;; Code:

(require 'ert)
(require 'capnp2-mode)
(require 'flymake)
(require 'imenu)

(defconst capnp2-nav-test-dir
  (expand-file-name "fixtures/" (file-name-directory (or load-file-name buffer-file-name)))
  "Directory of the test fixtures.")

(defconst capnp2-nav-test-capnp (or (getenv "CAPNP") (executable-find "capnp"))
  "The capnp program used by the integration tests, or nil.")

(defmacro capnp2-nav-test-with-file (file &rest body)
  "Visit fixture FILE in `capnp2-mode', run BODY, then kill the buffer."
  (declare (indent 1))
  `(let ((capnp2-import-path (list (expand-file-name "include" capnp2-nav-test-dir)))
         (create-lockfiles nil)
         (capnp2-program "capnp2-nav-test-no-such-program")
         (buffer (find-file-noselect (expand-file-name ,file capnp2-nav-test-dir))))
     (unwind-protect
         (with-current-buffer buffer
           (capnp2-mode)
           (goto-char (point-min))
           ,@body)
       (kill-buffer buffer))))

(defmacro capnp2-nav-test-with-text (text &rest body)
  "Run BODY in a `capnp2-mode' buffer containing TEXT.
Point is at the \"|\" in TEXT, which is removed."
  (declare (indent 1))
  `(with-temp-buffer
     (insert ,text)
     (capnp2-mode)
     (goto-char (point-min))
     (when (search-forward "|" nil t)
       (delete-char -1))
     ,@body))

(defun capnp2-nav-test-goto (string)
  "Move point to the start of the first STRING."
  (goto-char (point-min))
  (search-forward string)
  (goto-char (match-beginning 0)))

(defun capnp2-nav-test-definition (identifier)
  "Return (SUMMARY FILE LINE) for each definition of IDENTIFIER."
  (mapcar (lambda (item)
            (let* ((location (xref-item-location item))
                   (marker (xref-location-marker location)))
              (with-current-buffer (marker-buffer marker)
                (save-excursion
                  (goto-char marker)
                  (list (xref-item-summary item)
                        (file-relative-name buffer-file-name capnp2-nav-test-dir)
                        (line-number-at-pos))))))
          (xref-backend-definitions 'capnp2 identifier)))

(defun capnp2-nav-test-candidates ()
  "Return the completion candidates at point."
  (let ((capf (capnp2-completion-at-point)))
    (and capf (all-completions (buffer-substring-no-properties (nth 0 capf) (point))
                               (nth 2 capf)))))

;;;; Parsing, imenu, which-function, defuns

(ert-deftest capnp2-nav-test-imenu ()
  (capnp2-nav-test-with-file "main.capnp"
    (let ((index (capnp2-imenu-create-index)))
      (should (equal (mapcar #'car index)
                     '("Structs" "Interfaces" "Annotations" "Constants" "Aliases")))
      (should (equal (mapcar #'car (cdr (assoc "Structs" index))) '("Outer" "Holder")))
      (should (equal (mapcar #'car (cdr (assoc "Outer" (cdr (assoc "Structs" index)))))
                     '("Outer" "Inner" "Kind")))
      (should (equal (mapcar #'car (cdr (assoc "Aliases" index)))
                     '("Cxx" "Shapes" "Color" "Pt" "Sq")))
      (goto-char (cdr (assoc "Inner" (cdr (assoc "Outer" (cdr (assoc "Structs" index)))))))
      (should (looking-at "Inner {")))))

(ert-deftest capnp2-nav-test-imenu-members ()
  (capnp2-nav-test-with-file "main.capnp"
    (let* ((capnp2-imenu-include-members t)
           (outer (cdr (assoc "Outer" (cdr (assoc "Structs" (capnp2-imenu-create-index)))))))
      (should (equal (mapcar #'car outer)
                     '("Outer" "id" "Inner" "Kind" "inner" "kind" "none" "point"
                       "info" "shape" "square")))
      (should (equal (mapcar #'car (cdr (assoc "info" outer))) '("info" "name" "detail"))))))

(ert-deftest capnp2-nav-test-current-defun ()
  (capnp2-nav-test-with-file "main.capnp"
    (capnp2-nav-test-goto "value @0 :Int32")
    (should (equal (capnp2-current-defun) "Outer.Inner.value"))
    (capnp2-nav-test-goto "long @7")
    (should (equal (capnp2-current-defun) "Outer.info.detail.long"))
    (capnp2-nav-test-goto "none @3")
    (should (equal (capnp2-current-defun) "Outer.none"))
    (capnp2-nav-test-goto "verbose")
    (should (equal (capnp2-current-defun) "Store.Options.verbose"))
    (goto-char (point-min))
    (should-not (capnp2-current-defun))
    (require 'which-func)
    (capnp2-nav-test-goto "get @0")
    (should (equal (which-function) "Store.get"))))

(ert-deftest capnp2-nav-test-defun-movement ()
  (capnp2-nav-test-with-file "main.capnp"
    (capnp2-nav-test-goto "fancy @1")
    (beginning-of-defun)
    (should (looking-at "  enum Kind"))
    (beginning-of-defun)
    (should (looking-at "  struct Inner"))
    (beginning-of-defun)
    (should (looking-at "struct Outer"))
    (beginning-of-defun 2)
    (should (looking-at "const defaultName"))
    (capnp2-nav-test-goto "struct Inner")
    (end-of-defun)
    (should (looking-back "^  }\n" nil))
    (capnp2-nav-test-goto "struct Outer")
    (end-of-defun)
    (should (looking-at "\ninterface Store"))
    (capnp2-nav-test-goto "struct Outer")
    (beginning-of-defun -1)
    (should (looking-at "  struct Inner"))
    (capnp2-nav-test-goto "struct Holder")
    (mark-defun)
    (let ((region (string-trim (buffer-substring (point) (mark)))))
      (should (string-prefix-p "struct Holder {" region))
      (should (string-suffix-p "List(Color);\n}" region)))))

(ert-deftest capnp2-nav-test-sexp ()
  (capnp2-nav-test-with-file "main.capnp"
    (capnp2-nav-test-goto "{\n  id @0")
    (forward-sexp)
    (should (looking-at "\n\ninterface Store"))
    (backward-sexp)
    (should (looking-at "{\n  id @0"))))

(ert-deftest capnp2-nav-test-parse-strings-and-comments ()
  (capnp2-nav-test-with-text "const a :Text = \"x; { } # y\"; # struct No { }\nstruct B { c @0 :Text = \"}\"; }\n"
    (should (equal (mapcar #'capnp2--qualified-name (capnp2--flatten (capnp2--tree)))
                   '("a" "B" "B.c")))))

(ert-deftest capnp2-nav-test-parse-multiline-strings ()
  (let ((text "const d :Data = 0x\"01 02\n  03 04\";\nconst t :Text =\n  `a; b {\n  `c\n  ;\nstruct A { x @0 :Text; }\n")
        (file (make-temp-file "capnp2-nav-test" nil ".capnp")))
    (unwind-protect
        (progn
          (capnp2-nav-test-with-text text
            (should (equal (mapcar #'capnp2--qualified-name (capnp2--flatten (capnp2--tree)))
                           '("d" "t" "A" "A.x"))))
          (with-temp-file file (insert text))
          (should (equal (mapcar #'capnp2--qualified-name
                                 (capnp2--flatten (capnp2--file-tree file)))
                         '("d" "t" "A" "A.x"))))
      (delete-file file))))

(ert-deftest capnp2-nav-test-parse-half-typed-line ()
  (capnp2-nav-test-with-text "struct A {\n  foo\n  bar @3 :Int32;\n  baz\n  struct B {}\n}\n"
    (should (equal (mapcar #'capnp2--qualified-name (capnp2--flatten (capnp2--tree)))
                   '("A" "A.bar" "A.B")))))

;;;; Xref

(ert-deftest capnp2-nav-test-identifier-at-point ()
  (capnp2-nav-test-with-file "main.capnp"
    (capnp2-nav-test-goto "Shape;")
    (should (equal (capnp2--identifier-at-point) "Shapes.Shape"))
    (capnp2-nav-test-goto "Shapes.Shape;")
    (should (equal (capnp2--identifier-at-point) "Shapes"))
    (capnp2-nav-test-goto "amespace(")
    (should (equal (capnp2--identifier-at-point) "Cxx.namespace"))
    (capnp2-nav-test-goto "$label")
    (should (equal (capnp2--identifier-at-point) "label"))
    (capnp2-nav-test-goto "shapes.capnp\";")
    (should (equal (capnp2--identifier-at-point) "\"lib/shapes.capnp\""))
    (capnp2-nav-test-goto "Fixture")
    (should-not (capnp2--identifier-at-point))
    (capnp2-nav-test-goto "fixture\"")
    (should-not (capnp2--identifier-at-point))))

(ert-deftest capnp2-nav-test-definitions-same-file ()
  (capnp2-nav-test-with-file "main.capnp"
    (should (equal (capnp2-nav-test-definition "Outer.Inner")
                   '(("struct Outer.Inner" "main.capnp" 19))))
    (should (equal (capnp2-nav-test-definition "label")
                   '(("annotation label" "main.capnp" 14))))
    (should (equal (capnp2-nav-test-definition "Outer.none")
                   '(("field Outer.none" "main.capnp" 33))))
    (should (equal (capnp2-nav-test-definition ".Store.Options")
                   '(("struct Store.Options" "main.capnp" 53))))
    ;; Lexical scoping: Inner and Kind are visible inside Outer only.
    (capnp2-nav-test-goto "inner @1 :Inner")
    (should (equal (capnp2-nav-test-definition "Kind")
                   '(("enum Outer.Kind" "main.capnp" 24))))
    (goto-char (point-min))
    ;; Outside Outer, fall back to searching by name.
    (should (equal (capnp2-nav-test-definition "Kind")
                   '(("enum Outer.Kind" "main.capnp" 24))))
    (should-not (capnp2-nav-test-definition "NoSuchName"))))

(ert-deftest capnp2-nav-test-definitions-imports ()
  (capnp2-nav-test-with-file "main.capnp"
    (should (equal (capnp2-nav-test-definition "Color")
                   '(("enum Color" "lib/shapes.capnp" 8))))
    (should (equal (capnp2-nav-test-definition "Pt")
                   '(("struct Point" "lib/shapes.capnp" 3))))
    (should (equal (capnp2-nav-test-definition "Shapes.Shape")
                   '(("struct Shape" "lib/shapes.capnp" 17))))
    (should (equal (capnp2-nav-test-definition "Shapes.Shape.circle")
                   '(("field Shape.circle" "lib/shapes.capnp" 20))))
    (should (equal (capnp2-nav-test-definition "Sq")
                   '(("struct Square" "lib/shapes.capnp" 13))))
    (should (equal (capnp2-nav-test-definition "Cxx.namespace")
                   '(("annotation namespace" "include/capnp/c++.capnp" 4))))
    (should (equal (capnp2-nav-test-definition "\"lib/shapes.capnp\"")
                   `((,(expand-file-name "lib/shapes.capnp" capnp2-nav-test-dir)
                      "lib/shapes.capnp" 1))))
    ;; Not reachable by name from here, so found by searching imports.
    (should (equal (capnp2-nav-test-definition "green")
                   '(("enumerant Color.green" "lib/shapes.capnp" 10))))))

(ert-deftest capnp2-nav-test-definitions-unresolved-import ()
  (capnp2-nav-test-with-text "using Missing = import \"/nowhere/x.capnp\";\nstruct A { b @0 :Missing.B; }\n"
    (let ((capnp2-import-path nil)
          (capnp2-program "capnp2-nav-test-no-such-program"))
      (should (equal (mapcar #'xref-item-summary (xref-backend-definitions 'capnp2 "Missing"))
                     '("using Missing")))
      (should-not (xref-backend-definitions 'capnp2 "Missing.B")))))

(ert-deftest capnp2-nav-test-alias-nested-brands ()
  (with-temp-buffer
    (insert "struct Map(K, V) {\n  struct Entry {}\n}\n"
            "using E = Map(Text, List(Int32)).Entry;\n")
    (capnp2-mode)
    (let ((alias (seq-find (lambda (decl) (equal (capnp2--decl-name decl) "E"))
                           (capnp2--decl-children (capnp2--tree)))))
      (should (equal (capnp2--decl-name (capnp2--follow alias 0)) "Entry")))))

(ert-deftest capnp2-nav-test-alias-loop ()
  (capnp2-nav-test-with-text "using A = B;\nusing B = A;\n"
    (should (xref-backend-definitions 'capnp2 "A"))))

(ert-deftest capnp2-nav-test-xref-completion-table ()
  (capnp2-nav-test-with-file "main.capnp"
    (let ((table (xref-backend-identifier-completion-table 'capnp2)))
      (dolist (name '("Outer.Inner" "Store.Options" "Shapes.Square" "Cxx.namespace" "Pt"))
        (should (member name table))))))

(ert-deftest capnp2-nav-test-xref-find-definitions ()
  (capnp2-nav-test-with-file "main.capnp"
    (capnp2-nav-test-goto "Sq;")
    (let ((xref-prompt-for-identifier nil))
      (call-interactively #'xref-find-definitions))
    (should (equal (file-name-nondirectory buffer-file-name) "shapes.capnp"))
    (should (looking-at "Square {"))
    (kill-buffer)))

;;;; Completion

(ert-deftest capnp2-nav-test-complete-names ()
  (capnp2-nav-test-with-file "main.capnp"
    (capnp2-nav-test-goto "UInt64;\n\n  struct")
    (forward-char 2)
    (should (equal (capnp2-nav-test-candidates) '("UInt16" "UInt32" "UInt64" "UInt8")))
    (capnp2-nav-test-goto "Inner;")
    (forward-char 2)
    (should (member "Inner" (capnp2-nav-test-candidates)))
    (capnp2-nav-test-goto "Shape;")
    (should (equal (sort (capnp2-nav-test-candidates) #'string<)
                   '("Color" "Point" "Shape" "Square")))
    (capnp2-nav-test-goto "amespace(")
    (should (equal (sort (capnp2-nav-test-candidates) #'string<) '("name" "namespace")))
    (goto-char (point-max))
    (insert "str")
    (should (equal (capnp2-nav-test-candidates) '("stream" "struct")))
    (insert " X { y @0 :Outer.")
    (should (member "Inner" (capnp2-nav-test-candidates)))
    (should (member "none" (capnp2-nav-test-candidates)))
    (set-buffer-modified-p nil)))

(ert-deftest capnp2-nav-test-complete-nothing-in-comments-and-numbers ()
  (capnp2-nav-test-with-text "# Out|\nconst a :Float32 = 3.1|4;\n"
    (should-not (capnp2-completion-at-point))
    (search-forward "3.1")
    (should-not (capnp2-completion-at-point))))

(ert-deftest capnp2-nav-test-complete-imports ()
  (capnp2-nav-test-with-file "main.capnp"
    (goto-char (point-max))
    (insert "using X = import \"lib/sh")
    (should (equal (capnp2-nav-test-candidates) '("shapes.capnp")))
    (insert "\";\nusing Y = import \"/capnp/c")
    (should (equal (capnp2-nav-test-candidates) '("c++.capnp")))
    (insert "\";\nconst z :Text = \"lib/")
    (should-not (capnp2-completion-at-point))
    (set-buffer-modified-p nil)))

;;;; Ids and ordinals

(ert-deftest capnp2-nav-test-generate-id ()
  (let ((ids (cl-loop repeat 200 collect (capnp2-generate-id))))
    (should (= (length (delete-dups (copy-sequence ids))) 200))
    (dolist (id ids)
      (should (string-match-p "\\`@0x[89a-f][0-9a-f]\\{15\\}\\'" id)))))

(ert-deftest capnp2-nav-test-insert-file-id ()
  (capnp2-nav-test-with-text "# A file.\n|\nstruct Foo| {}\n"
    (capnp2-insert-file-id)
    (should (looking-back "^@0x[0-9a-f]\\{16\\};" (line-beginning-position)))
    (search-forward "Foo")
    (capnp2-insert-file-id)
    (should (looking-back "struct Foo @0x[0-9a-f]\\{16\\}" (line-beginning-position)))))

(ert-deftest capnp2-nav-test-next-ordinal ()
  (capnp2-nav-test-with-file "main.capnp"
    (capnp2-nav-test-goto "shape @8")
    (should (= (capnp2-next-ordinal) 10))
    (capnp2-nav-test-goto "name @5")
    (should (= (capnp2-next-ordinal) 10))
    (capnp2-nav-test-goto "color @1")
    (should (= (capnp2-next-ordinal) 2))
    (capnp2-nav-test-goto "fancy @1")
    (should (= (capnp2-next-ordinal) 2))
    (capnp2-nav-test-goto "put @1")
    (should (= (capnp2-next-ordinal) 2))
    (capnp2-nav-test-goto "verbose @0")
    (should (= (capnp2-next-ordinal) 1))
    (capnp2-nav-test-goto "struct Outer")
    (should-not (capnp2-next-ordinal))
    (goto-char (point-min))
    (should-not (capnp2-next-ordinal))))

(ert-deftest capnp2-nav-test-insert-next-ordinal ()
  (capnp2-nav-test-with-text "struct A {\n  old @2! :union { x @0 :Int8; y @1 :Int8; }\n  z|\n}\n"
    (capnp2-insert-next-ordinal)
    (should (looking-back "  z @3" (line-beginning-position))))
  (capnp2-nav-test-with-text "struct A {\n  |\n  struct B { q @7 :Int8; }\n}\n"
    (capnp2-insert-next-ordinal)
    (should (looking-back "^  @0" (line-beginning-position))))
  (capnp2-nav-test-with-text "struct A { a @0x10 :Int8; b @010 :Int8; | }\n"
    (should (= (capnp2-next-ordinal) 17)))
  (capnp2-nav-test-with-text "interface I {\n  m @0 [T] (a :T) -> (b :T);\n  n|\n}\n"
    (capnp2-insert-next-ordinal)
    (should (looking-back "n @1" (line-beginning-position))))
  (capnp2-nav-test-with-text "|"
    (should-error (capnp2-insert-next-ordinal) :type 'user-error)))

(ert-deftest capnp2-nav-test-keymap ()
  (should (eq (lookup-key capnp2-mode-map (kbd "C-c C-c")) #'capnp2-compile))
  (should (eq (lookup-key capnp2-mode-map (kbd "C-c C-i")) #'capnp2-insert-file-id))
  (should (eq (lookup-key capnp2-mode-map (kbd "C-c C-o")) #'capnp2-insert-next-ordinal)))

;;;; Compilation and capnp

(ert-deftest capnp2-nav-test-compilation-regexp ()
  (with-temp-buffer
    (let ((default-directory capnp2-nav-test-dir))
      (insert "Compilation started\n"
              "main.capnp:20:12-18: error: Not defined: Colour\n"
              "main.capnp:9: error: Spans lines.\n"
              "capnp compile: no outputs specified\n")
      (capnp2-compilation-mode)
      (goto-char (point-min))
      (compilation-next-error 1)
      (should (looking-at "main.capnp:20:12-18:"))
      (compilation-next-error 1)
      (should (looking-at "main.capnp:9:"))
      (should-error (compilation-next-error 1)))))

(defun capnp2-nav-test-flymake (buffer)
  "Run `capnp2-flymake' in BUFFER and return its diagnostics as lists."
  (with-current-buffer buffer
    (let (result (done nil))
      (capnp2-flymake (lambda (diagnostics &rest _) (setq result diagnostics done t)))
      (while (not done)
        (accept-process-output nil 0.1))
      (mapcar (lambda (diagnostic)
                (list (line-number-at-pos (flymake-diagnostic-beg diagnostic))
                      (buffer-substring (flymake-diagnostic-beg diagnostic)
                                        (flymake-diagnostic-end diagnostic))
                      (flymake-diagnostic-type diagnostic)
                      (flymake-diagnostic-text diagnostic)))
              result))))

(ert-deftest capnp2-nav-test-flymake ()
  (skip-unless (and capnp2-nav-test-capnp (file-executable-p capnp2-nav-test-capnp)))
  (capnp2-nav-test-with-file "main.capnp"
    (let ((capnp2-program capnp2-nav-test-capnp)
          (files (directory-files capnp2-nav-test-dir)))
      (should-not (capnp2-nav-test-flymake (current-buffer)))
      (capnp2-nav-test-goto "color @1 :Color")
      (replace-match "color @1 :Colour")
      (capnp2-nav-test-goto "kind @2")
      (replace-match "kind @1")
      (should (buffer-modified-p))
      (should (equal (sort (capnp2-nav-test-flymake (current-buffer))
                           (lambda (a b) (< (car a) (car b))))
                     '((21 "Colour" :error "Not defined: Colour")
                       (29 "1" :error "Ordinal @1 originally used here.")
                       (30 "1" :error "Duplicate ordinal number.")
                       (33 "3" :error "Skipped ordinal @2.  Ordinals must be sequential with no holes."))))
      (should (equal (directory-files capnp2-nav-test-dir) files))
      (set-buffer-modified-p nil))))

(ert-deftest capnp2-nav-test-flymake-other-file ()
  (skip-unless (and capnp2-nav-test-capnp (file-executable-p capnp2-nav-test-capnp)))
  (let ((dir (make-temp-file "capnp2-nav-test" t)))
    (unwind-protect
        (progn
          (with-temp-file (expand-file-name "b.capnp" dir)
            (insert "@0xd2f1e5a6c7b80911;\nstruct B { x @0 :Nope; }\n"))
          (with-temp-buffer
            (insert "@0xe2f1e5a6c7b80911;\nusing import \"b.capnp\".B;\nstruct A { b @0 :B; }\n")
            (capnp2-mode)
            (let ((capnp2-program capnp2-nav-test-capnp)
                  (default-directory (file-name-as-directory dir)))
              (should (equal (capnp2-nav-test-flymake (current-buffer))
                             '((1 "@0xe2f1e5a6c7b80911;" :error
                                  "b.capnp:2: Not defined: Nope")))))))
      (delete-directory dir t))))

(ert-deftest capnp2-nav-test-compile ()
  (skip-unless (and capnp2-nav-test-capnp (file-executable-p capnp2-nav-test-capnp)))
  (capnp2-nav-test-with-file "main.capnp"
    (let* ((capnp2-program capnp2-nav-test-capnp)
           (compilation-read-command nil)
           (command (capnp2--compile-default-command)))
      (should (string-match-p "compile -o- .* -- main\\.capnp >/dev/null\\'" command))
      (should (= 0 (call-process-shell-command command)))
      (let ((capnp2-compile-command "capnp compile -oc++"))
        (should (equal (capnp2--compile-default-command) "capnp compile -oc++ main.capnp")))
      (capnp2-nav-test-goto "color @1 :Color")
      (replace-match "color @1 :Colour")
      (let ((save-silently t)
            (compilation-ask-about-save nil)
            (backup-inhibited t))
        (save-buffer)
        (unwind-protect
            (let ((compilation-buffer (capnp2-compile command)))
              (with-current-buffer compilation-buffer
                (while (get-buffer-process (current-buffer))
                  (accept-process-output nil 0.1)))
              (goto-char (point-min))
              (next-error)
              (should (equal (file-name-nondirectory buffer-file-name) "main.capnp"))
              (should (= (line-number-at-pos) 21))
              (should (looking-at "Colour"))
              (kill-buffer compilation-buffer))
          (capnp2-nav-test-goto "color @1 :Colour")
          (replace-match "color @1 :Color")
          (save-buffer))))))

(ert-deftest capnp2-nav-test-insert-id-with-capnp ()
  (skip-unless (and capnp2-nav-test-capnp (file-executable-p capnp2-nav-test-capnp)))
  (capnp2-nav-test-with-text "|"
    (let ((capnp2-program capnp2-nav-test-capnp))
      (capnp2-insert-file-id t)
      (should (string-match-p "\\`@0x[89a-f][0-9a-f]\\{15\\};\\'" (buffer-string))))))

(defconst capnp2-nav-test-remote-spellings
  (let ((up (lambda (n) (apply #'concat (make-list n "../")))))
    (append
     (mapcar (lambda (n) (concat (funcall up n) "ssh:example.invalid:x.capnp")) '(1 2 3 19 20))
     (mapcar (lambda (n) (concat "/" (funcall up n) "ssh:example.invalid:x.capnp")) '(1 2 3 19))
     (list (concat "a/" (funcall up 20) "/ssh:example.invalid:/x.capnp")
           "/../ssh:example.invalid:/x.capnp"
           "/ssh:example.invalid:/x.capnp"
           "//ssh:example.invalid:/x.capnp"
           "//ssh:example.invalid:x.capnp"
           "//ssh:example.invalid:~/x.capnp"
           "~/../../ssh:example.invalid:x.capnp"
           "//sudo::x.capnp"
           "/sudo::/x.capnp"
           "$CAPNP2_TEST_REMOTE/x.capnp"
           "${CAPNP2_TEST_REMOTE}/x.capnp"
           "/:/ssh:example.invalid:/x.capnp"
           "/:/tmp/x.capnp"
           "/ssh:example.invalid|sudo::/x.capnp")))
  "Import strings that name remote files in some spelling.")

(defmacro capnp2-nav-test-with-trap (calls &rest body)
  "Run BODY with a file name handler that records operations in CALLS.
The handler claims every name containing \"ssh:\", \"sudo:\" or
\".tar/\", and every name quoted with \"/:\".  `file-remote-p' is answered as Tramp
answers it, from a method prefix at the start of the name, and is not
recorded."
  (declare (indent 1))
  `(let* ((handler
           (lambda (operation &rest args)
             (if (eq operation 'file-remote-p)
                 (and (string-match "\\`/\\(?:ssh\\|sudo\\):[^:/]*:" (car args))
                      (match-string 0 (car args)))
               (push (cons operation args) ,calls)
               (let ((inhibit-file-name-handlers
                      (cons (cdr (car file-name-handler-alist))
                            inhibit-file-name-handlers))
                     (inhibit-file-name-operation operation))
                 (apply operation args)))))
          (file-name-handler-alist
           (list (cons "\\(?:ssh\\|sudo\\):\\|\\`/:\\|\\.tar/" handler)))
          (process-environment
           (cons "CAPNP2_TEST_REMOTE=../../ssh:example.invalid:/tmp"
                 process-environment)))
     ,@body))

(ert-deftest capnp2-nav-test-import-path-is-local ()
  (should (safe-local-variable-p 'capnp2-import-path '("/usr/include" "schemas")))
  (should (safe-local-variable-p 'capnp2-import-path '("/ssh:example.invalid:/tmp")))
  (should-not (safe-local-variable-p 'capnp2-import-path "/usr/include"))
  (should-not (safe-local-variable-p 'capnp2-import-path '("a" . "b")))
  (should-not (safe-local-variable-p 'capnp2-import-path '(("/usr/include"))))
  (let* ((dir (file-name-as-directory (make-temp-file "capnp2-dirs-" t)))
         (inc (expand-file-name "inc/" dir))
         (calls nil))
    (unwind-protect
        (progn
          (make-directory inc)
          (capnp2-nav-test-with-trap calls
            (let* ((default-directory dir)
                   (capnp2-program "capnp2-test-no-such-program")
                   (expected (list (directory-file-name (file-truename inc))))
                   (capnp2-import-path (append capnp2-nav-test-remote-spellings
                                               '("inc" "/:/tmp" "/:" "$HOME"))))
              (should (equal (capnp2--import-dirs) expected))
              (let ((default-directory (concat "/:" dir)))
                (should (equal (capnp2--import-dirs) expected)))
              (let ((default-directory "/ssh:example.invalid:/w/"))
                (should-not (capnp2--import-dirs)))))
          (should-not calls))
      (delete-directory dir t))))

(ert-deftest capnp2-nav-test-import-dir-in-archive-name ()
  (let* ((dir (file-name-as-directory (make-temp-file "capnp2-tar-" t)))
         (sub (expand-file-name "a.tar/sub/" dir))
         (calls nil))
    (unwind-protect
        (progn
          (make-directory sub t)
          (with-temp-file (expand-file-name "x.capnp" sub)
            (insert "using Y = import \"y.capnp\";\n"))
          (with-temp-file (expand-file-name "y.capnp" sub)
            (insert "struct Q {}\n"))
          (setq sub (directory-file-name (file-truename sub)))
          (capnp2-nav-test-with-trap calls
            (let ((default-directory dir)
                  (capnp2-program "capnp2-test-no-such-program")
                  (capnp2-import-path '("a.tar/sub" "a.tar/sub/" "a.tar/./sub")))
              (should (equal (capnp2--import-dirs) (list sub)))
              (capnp2-nav-test-with-text "using X = import \"/x.capnp\";\n"
                (should-not (xref-backend-definitions 'capnp2 "\"/x.capnp\""))
                (should-not (xref-backend-definitions 'capnp2 "X.Y.Q")))))
          (should-not calls))
      (delete-directory dir t))))

(ert-deftest capnp2-nav-test-import-string-stays-local ()
  (let* ((dir (file-name-as-directory (make-temp-file "capnp2-local-" t)))
         (calls nil))
    (unwind-protect
        (capnp2-nav-test-with-trap calls
          (let ((default-directory dir)
                (capnp2-import-path (list dir)))
            (dolist (path capnp2-nav-test-remote-spellings)
              (with-temp-buffer
                (insert "using A = import \"" path "\";\nstruct S { a @0 :A. }\n")
                (capnp2-mode)
                (should-not (xref-backend-definitions
                             'capnp2 (concat "\"" path "\"")))
                (should-not (xref-backend-definitions 'capnp2 "A.B"))
                (xref-backend-identifier-completion-table 'capnp2)
                (goto-char (point-min))
                (search-forward ".capnp")
                (let ((capf (capnp2-completion-at-point)))
                  (should capf)
                  (should-not (all-completions
                               (buffer-substring-no-properties (nth 0 capf) (point))
                               (nth 2 capf))))
                (search-forward ":A.")
                (should-not (nth 2 (capnp2-completion-at-point)))))))
      (delete-directory dir t))
    (should-not calls)))

(ert-deftest capnp2-nav-test-import-claimed-by-handler ()
  (let* ((dir (file-name-as-directory (make-temp-file "capnp2-claimed-" t)))
         (calls nil))
    (unwind-protect
        (progn
          (with-temp-file (expand-file-name "ssh:claimed.capnp" dir)
            (insert "struct Claimed {}\n"))
          (with-temp-file (expand-file-name "plain.capnp" dir)
            (insert "struct Plain {}\n"))
          (capnp2-nav-test-with-trap calls
            (let ((default-directory dir))
              (with-temp-buffer
                (insert "using C = import \"ssh:claimed.capnp\";\n"
                        "using P = import \"plain.capnp\";\n")
                (capnp2-mode)
                (should-not (xref-backend-definitions 'capnp2 "\"ssh:claimed.capnp\""))
                (should (xref-backend-definitions 'capnp2 "\"plain.capnp\""))
                (should (xref-backend-definitions 'capnp2 "P.Plain"))
                (let ((default-directory (concat "/:" dir)))
                  (should (xref-backend-definitions 'capnp2 "P.Plain"))))))
          (should-not calls))
      (delete-directory dir t))))

(ert-deftest capnp2-nav-test-remote-buffer-follows-no-imports ()
  (let ((calls nil))
    (capnp2-nav-test-with-trap calls
      (let ((default-directory "/ssh:example.invalid:/w/"))
        (with-temp-buffer
          (insert "using A = import \"a.capnp\";\nusing B = import \"/b.capnp\";\n"
                  "struct S { a @0 :A. }\n")
          (capnp2-mode)
          (should-not (xref-backend-definitions 'capnp2 "\"a.capnp\""))
          (should-not (xref-backend-definitions 'capnp2 "\"/b.capnp\""))
          (should-not (xref-backend-definitions 'capnp2 "A.X"))
          (goto-char (point-min))
          (search-forward "\"a")
          (should-not (all-completions "a" (nth 2 (capnp2-completion-at-point)))))))
    (should-not calls)))

(ert-deftest capnp2-nav-test-symlink-imports ()
  (let ((dir (file-name-as-directory (make-temp-file "capnp2-links-" t))))
    (unwind-protect
        (progn
          (make-directory (expand-file-name "lib" dir))
          (with-temp-file (expand-file-name "lib/a.capnp" dir)
            (insert "struct A {}\n"))
          (make-symbolic-link "lib" (expand-file-name "link" dir))
          (make-symbolic-link "loop2" (expand-file-name "loop1" dir))
          (make-symbolic-link "loop1" (expand-file-name "loop2" dir))
          (let ((default-directory dir)
                (capnp2-program "capnp2-test-no-such-program")
                (capnp2-import-path '("loop1" "lib")))
            (should (equal (capnp2--import-dirs)
                           (list (directory-file-name
                                  (file-truename (expand-file-name "lib" dir))))))
            (with-temp-buffer
              (insert "using L = import \"link/a.capnp\";\n"
                      "using C = import \"loop1/a.capnp\";\n"
                      "struct S { a @0 :C. }\n")
              (capnp2-mode)
              (should (equal (xref-location-group
                              (xref-item-location
                               (car (xref-backend-definitions 'capnp2 "L.A"))))
                             (file-truename (expand-file-name "lib/a.capnp" dir))))
              (should-not (xref-backend-definitions 'capnp2 "C.A"))
              (goto-char (point-min))
              (search-forward ":C.")
              (should-not (nth 2 (capnp2-completion-at-point))))))
      (delete-directory dir t))))

(ert-deftest capnp2-nav-test-using-target-comments ()
  (let ((dir (file-name-as-directory (make-temp-file "capnp2-using-" t))))
    (unwind-protect
        (progn
          (with-temp-file (expand-file-name "b.capnp" dir)
            (insert "struct T { x @0 :Int32; }\n"))
          (with-temp-file (expand-file-name "h#1.capnp" dir)
            (insert "struct H { y @0 :Int32; }\n"))
          (let ((default-directory dir)
                (capnp2-program "capnp2-test-no-such-program"))
            (capnp2-nav-test-with-text
                (concat "using B = import \"b.capnp\" # the library\n;\n"
                        "using X = import \"b.capnp\" # its struct\n  .T;\n"
                        "using Y = B.T # again\n;\n"
                        "using import \"b.capnp\".T # unnamed\n;\n"
                        "using H = import \"h#1.capnp\"; # hash in the name\n"
                        "struct S { a @0 :X.| }\n")
              (should (equal (mapcar (lambda (decl)
                                       (list (capnp2--decl-name decl)
                                             (capnp2--decl-target decl)))
                                     (seq-filter (lambda (decl)
                                                   (eq (capnp2--decl-kind decl) 'using))
                                                 (capnp2--flatten (capnp2--tree))))
                             '(("B" "import\"b.capnp\"")
                               ("X" "import\"b.capnp\".T")
                               ("Y" "B.T")
                               ("T" "import\"b.capnp\".T")
                               ("H" "import\"h#1.capnp\""))))
              (dolist (name '("B.T" "X" "Y" "T"))
                (should (equal (mapcar #'xref-item-summary
                                       (xref-backend-definitions 'capnp2 name))
                               '("struct T"))))
              (dolist (name '("X.x" "Y.x" "B.T.x"))
                (should (equal (mapcar #'xref-item-summary
                                       (xref-backend-definitions 'capnp2 name))
                               '("field T.x"))))
              (should (equal (mapcar #'xref-item-summary
                                     (xref-backend-definitions 'capnp2 "H.H"))
                             '("struct H")))
              (should (equal (nth 2 (capnp2-completion-at-point)) '("x")))))
          (let ((default-directory dir))
            (capnp2-nav-test-with-text "using B = import # the library\n  \"b.c|apnp\";\n"
              (should (equal (capnp2--identifier-at-point) "\"b.capnp\""))
              (should (capnp2--import-string (nth 8 (syntax-ppss)))))))
      (delete-directory dir t))))

(ert-deftest capnp2-nav-test-unreadable-import ()
  (let* ((dir (make-temp-file "capnp2-unreadable-" t))
         (unreadable (expand-file-name "secret.capnp" dir)))
    (unwind-protect
        (progn
          (with-temp-file unreadable (insert "struct Secret {}\n"))
          (set-file-modes unreadable #o000)
          (skip-unless (not (file-readable-p unreadable)))
          (with-temp-buffer
            (insert "using U = import \"secret.capnp\";\nstruct Good { x @0 :U.| }\n")
            (let ((default-directory (file-name-as-directory dir)))
              (capnp2-mode)
              (should-not (xref-backend-definitions 'capnp2 "NonExistent"))
              (should-not (xref-backend-definitions 'capnp2 "\"secret.capnp\""))
              (should (member "Good" (xref-backend-identifier-completion-table 'capnp2)))
              (goto-char (point-min))
              (search-forward "U.")
              (delete-char 1)
              (should (equal (nth 2 (capnp2-completion-at-point)) nil)))))
      (when (file-exists-p unreadable) (set-file-modes unreadable #o600))
      (delete-directory dir t))))

(ert-deftest capnp2-nav-test-flymake-remote-cleanup-and-panic ()
  (let ((dir (make-temp-file "capnp2-flymake-edge-" t)))
    (unwind-protect
        (progn
          (let ((default-directory "/ssh:example.invalid:/tmp/")
                (reported nil))
            (with-temp-buffer
              (capnp2-mode)
              (should-not (memq #'capnp2-flymake flymake-diagnostic-functions))
              (capnp2-flymake (lambda (&rest args) (setq reported args)))
              (should (eq (car reported) :panic))))
          (let ((capnp2-program "/bin/sh")
                (default-directory (file-name-as-directory dir)))
            (cl-letf (((symbol-function 'make-process)
                       (lambda (&rest _) (error "spawn failed"))))
              (with-temp-buffer
                (insert "struct A {}\n")
                (capnp2-mode)
                (should-error (capnp2-flymake #'ignore))))
            (should-not (directory-files dir nil "\\`\\.flymake-"))
            (should-not (seq-some (lambda (b)
                                    (string-prefix-p " *capnp2-flymake*" (buffer-name b)))
                                  (buffer-list))))
          (let ((fail (expand-file-name "fail-capnp" dir)))
            (with-temp-file fail (insert "#!/bin/sh\necho 'fatal crash' >&2\nexit 2\n"))
            (set-file-modes fail #o755)
            (let ((capnp2-program fail)
                  (default-directory (file-name-as-directory dir))
                  (reported nil))
              (with-temp-buffer
                (insert "struct A {}\n")
                (capnp2-mode)
                (capnp2-flymake (lambda (&rest args) (setq reported args)))
                (let ((deadline (+ (float-time) 5)))
                  (while (and (null reported) (< (float-time) deadline))
                    (accept-process-output nil 0.05)))
                (should (eq (car reported) :panic))))))
      (delete-directory dir t))))

(ert-deftest capnp2-nav-test-ordinal-eof-comments-and-annotations ()
  (capnp2-nav-test-with-text "struct Foo {\n  x @0 :Int32;\n  y|"
    (should (= (capnp2-next-ordinal) 1))
    (should (equal (capnp2-current-defun) "Foo")))
  (capnp2-nav-test-with-text "struct # c\nFoo {\n  a # c\n    @0 :Int32;\n  b|\n}\n"
    (should (= (capnp2-next-ordinal) 1))
    (should (equal (mapcar #'car (capnp2-imenu-create-index)) '("Structs"))))
  (capnp2-nav-test-with-text "$opt(\n  using = \"hello\",\n  union = 1\n);\nstruct Foo {\n  $ann(\n    fake @99\n  );\n  a @0 :Int32;\n  b|\n}\n"
    (should (= (capnp2-next-ordinal) 1))
    (should-not (assoc "Aliases" (capnp2-imenu-create-index))))
  (capnp2-nav-test-with-text "@0xbf5147cbbecf40c1\nstruct Foo {\n  a @0 :Int32;\n  b|\n}\n"
    (should (= (capnp2-next-ordinal) 1))
    (should (equal (capnp2-current-defun) "Foo")))
  (capnp2-nav-test-with-text "$foo(1)\nstruct Foo {\n  a @0 :Int32;\n  b|\n}\n"
    (should (= (capnp2-next-ordinal) 1))
    (should (equal (capnp2-current-defun) "Foo"))))

;;; capnp2-nav-test.el ends here
