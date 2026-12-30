;;; capnp2-syntax-test.el --- Syntax tests for capnp2-mode -*- lexical-binding: t; -*-

;;; Commentary:

;; Syntax table and `syntax-propertize' behaviour, checked against the
;; Cap'n Proto 1.4.0 lexer.

;;; Code:

(require 'ert)
(require 'capnp2-mode)

(defmacro capnp2-syntax-test--with (text &rest body)
  "Evaluate BODY in a `capnp2-mode' buffer containing TEXT."
  (declare (indent 1))
  `(with-temp-buffer
     (insert ,text)
     (capnp2-mode)
     (syntax-propertize (point-max))
     (goto-char (point-min))
     ,@body))

(defun capnp2-syntax-test--state (needle)
  "Return the `syntax-ppss' state just after the first NEEDLE."
  (goto-char (point-min))
  (search-forward needle)
  (syntax-ppss))

(defun capnp2-syntax-test--in-string (needle)
  "Return non-nil if the text after NEEDLE is inside a string."
  (nth 3 (capnp2-syntax-test--state needle)))

(defun capnp2-syntax-test--in-comment (needle)
  "Return non-nil if the text after NEEDLE is inside a comment."
  (nth 4 (capnp2-syntax-test--state needle)))

(ert-deftest capnp2-syntax-test-comment ()
  (capnp2-syntax-test--with "x @0 :Text; # note\ny @1 :Text;\n"
    (should (capnp2-syntax-test--in-comment "# no"))
    (should-not (capnp2-syntax-test--in-comment "y @"))))

(ert-deftest capnp2-syntax-test-comment-after-backslash ()
  (capnp2-syntax-test--with "# ends here \\\nstruct Foo {}\n"
    (should (capnp2-syntax-test--in-comment "# ends"))
    (should-not (capnp2-syntax-test--in-comment "struct"))
    (should-not (nth 8 (capnp2-syntax-test--state "Foo")))))

(ert-deftest capnp2-syntax-test-string-escapes ()
  (capnp2-syntax-test--with "const a :Text = \"a\\\"b # c\"; const b :Text = \"\";\n"
    (should (capnp2-syntax-test--in-string "a\\\""))
    (should (capnp2-syntax-test--in-string "b #"))
    (should-not (capnp2-syntax-test--in-string "; const b"))
    (should-not (capnp2-syntax-test--in-comment "; const b"))))

(ert-deftest capnp2-syntax-test-unterminated-quote ()
  (capnp2-syntax-test--with "const a :Text = \"oops;\nstruct Foo {}\n"
    (should (capnp2-syntax-test--in-string "oops"))
    (should-not (nth 8 (capnp2-syntax-test--state "struct")))
    (should (equal (car (syntax-ppss (point-max))) 0))))

(ert-deftest capnp2-syntax-test-unterminated-quote-at-eob ()
  (capnp2-syntax-test--with "const a :Text = \"abc"
    (should (capnp2-syntax-test--in-string "ab"))
    (font-lock-ensure)
    (should (eq (get-text-property (1- (point-max)) 'face)
                'font-lock-string-face))))

(ert-deftest capnp2-syntax-test-unterminated-quote-backslash ()
  (capnp2-syntax-test--with "const a :Text = \"oops\\\nstruct Foo {}\n"
    (should (capnp2-syntax-test--in-string "oops"))
    (should-not (nth 8 (capnp2-syntax-test--state "struct")))))

(ert-deftest capnp2-syntax-test-unterminated-quote-edit ()
  (capnp2-syntax-test--with "const a :Text = \"oops;\nconst b :Text = \"x\";\n"
    (should-not (capnp2-syntax-test--in-string "const b"))
    (goto-char (point-min))
    (search-forward "oops")
    (insert "\"")
    (syntax-propertize (point-max))
    (should-not (capnp2-syntax-test--in-string "\";"))
    (should (capnp2-syntax-test--in-string "\"x"))
    (should-not (capnp2-syntax-test--in-string "const b"))))

(ert-deftest capnp2-syntax-test-apostrophe ()
  (capnp2-syntax-test--with "# Cap'n Proto\nstruct Foo {} # it's\nstruct Bar {}\n"
    (should-not (nth 8 (capnp2-syntax-test--state "struct Ba")))
    (should (eq (char-syntax ?') ?.))))

(ert-deftest capnp2-syntax-test-backtick ()
  (capnp2-syntax-test--with "const a :Text =\n  `line \"one # two\n  `line two;\nstruct Foo {}\n"
    (should (capnp2-syntax-test--in-string "\"one"))
    (should (capnp2-syntax-test--in-string "# two"))
    (should-not (capnp2-syntax-test--in-comment "# two"))
    (should (capnp2-syntax-test--in-string "two;"))
    (should-not (nth 8 (capnp2-syntax-test--state "struct")))))

(ert-deftest capnp2-syntax-test-backtick-backslash ()
  (capnp2-syntax-test--with "const a :Text =\n  `ends with \\\n  ;\nstruct Foo {}\n"
    (should (capnp2-syntax-test--in-string "ends"))
    (should-not (nth 8 (capnp2-syntax-test--state "  ;")))
    (should-not (nth 8 (capnp2-syntax-test--state "struct")))))

(ert-deftest capnp2-syntax-test-backtick-in-comment ()
  (capnp2-syntax-test--with "# a `quoted` word\nstruct Foo {}\n"
    (should-not (nth 8 (capnp2-syntax-test--state "struct")))))

(ert-deftest capnp2-syntax-test-hex-binary ()
  (capnp2-syntax-test--with "const d :Data = 0x\"01 02\n  03\"; struct Foo {}\n"
    (should (capnp2-syntax-test--in-string "02"))
    (should (capnp2-syntax-test--in-string "  0"))
    (should-not (nth 8 (capnp2-syntax-test--state "struct")))))

(ert-deftest capnp2-syntax-test-identifiers ()
  (capnp2-syntax-test--with "my_field2 @0 :UInt8;"
    (should (equal (thing-at-point 'symbol t) "my_field2"))
    (should (eq (char-syntax ?@) ?.))
    (should (eq (char-syntax ?$) ?.))))

(ert-deftest capnp2-syntax-test-sexp-motion ()
  (capnp2-syntax-test--with "struct Foo { # }\n  x @0 :Text = \"}\";\n} struct Bar {}\n"
    (search-forward "{")
    (backward-char)
    (forward-sexp)
    (should (looking-at " struct Bar"))
    (goto-char (point-min))
    (search-forward "= ")
    (forward-sexp)
    (should (looking-at ";"))))

(ert-deftest capnp2-syntax-test-narrowing ()
  (capnp2-syntax-test--with "struct Foo {\n  x @0 :Text = \"a;b\";\n}\n"
    (search-forward "x @0")
    (narrow-to-region (line-beginning-position) (line-end-position))
    (should (capnp2-syntax-test--in-string "a;"))
    (should-not (nth 8 (capnp2-syntax-test--state "x @")))))

(ert-deftest capnp2-syntax-test-multiline-hex-search-bound ()
  (let ((body (apply #'concat
                     (make-list 30 "  00 11 22 33 44 55 66 77 88 99 aa bb cc dd ee ff\n"))))
    (with-temp-buffer
      (insert "@0x8000000000000001;\nconst blob :Data = 0x\"\n" body "\";\nstruct Foo { x @0 :Int32; }\n")
      (capnp2-mode)
      (goto-char (point-min))
      (forward-line 3)
      (should (nth 3 (syntax-ppss)))
      (should (eq (capnp2-indent-line) 'noindent)))))

(ert-deftest capnp2-syntax-test-multiline-hex-incremental ()
  (with-temp-buffer
    (capnp2-mode)
    (insert "const d :Data = 0x\"01 02\n  03 04\";\nstruct Foo {}\n")
    (font-lock-ensure)
    (goto-char (point-min))
    (search-forward "04\"")
    (delete-char -1)
    (save-excursion
      (font-lock-fontify-region (line-beginning-position) (line-end-position)))
    (goto-char (point-min))
    (search-forward "struct")
    (should-not (nth 8 (syntax-ppss (match-beginning 0))))
    (should (eq (get-text-property (match-beginning 0) 'face) 'capnp2-keyword-face)))
  (with-temp-buffer
    (capnp2-mode)
    (dolist (ch (string-to-list "const d :Data = 0x\"01 02\n  03 04\";\nstruct Foo {}\n"))
      (let ((p (point)))
        (insert ch)
        (save-excursion
          (font-lock-fontify-region
           (save-excursion (goto-char p) (line-beginning-position))
           (line-end-position)))))
    (goto-char (point-min))
    (search-forward "01")
    (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-string-face))
    (search-forward "03")
    (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-string-face))
    (search-forward "struct")
    (should (eq (get-text-property (match-beginning 0) 'face) 'capnp2-keyword-face))))

;;; capnp2-syntax-test.el ends here
