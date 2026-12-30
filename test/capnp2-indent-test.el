;;; capnp2-indent-test.el --- Indentation tests for capnp2-mode -*- lexical-binding: t; -*-

;;; Commentary:

;; Indentation tests.  Run from the package directory with:
;;   `emacs -Q --batch -L . -l test/capnp2-indent-test.el -f ert-run-tests-batch-and-exit`

;;; Code:

(require 'ert)
(require 'capnp2-mode)

(defmacro capnp2-test--with-buffer (text &rest body)
  "Run BODY in a `capnp2-mode' buffer containing TEXT, point at start."
  (declare (indent 1) (debug t))
  `(with-temp-buffer
     (insert ,text)
     (capnp2-mode)
     (setq indent-tabs-mode nil)
     (goto-char (point-min))
     (let ((inhibit-message t))
       ,@body)))

(defun capnp2-test--reindent (text &optional strip)
  "Return TEXT after `indent-region'.  With STRIP, remove indentation first."
  (capnp2-test--with-buffer text
    (when strip
      (while (re-search-forward "^[ \t]+" nil t) (replace-match "")))
    (indent-region (point-min) (point-max))
    (buffer-string)))

(defun capnp2-test--check (text)
  "Assert that TEXT is indented correctly and stably.
TEXT must survive reindenting as is, and be restored after all its
indentation is stripped."
  (should (equal (capnp2-test--reindent text) text))
  (should (equal (capnp2-test--reindent text t) text)))

(ert-deftest capnp2-indent-blocks ()
  "Braces indent by `capnp2-indent-offset'."
  (capnp2-test--check "\
@0xa1b2c3d4e5f60718;

using Cxx = import \"/capnp/c++.capnp\";

struct Point $doc(\"a 2D point\") {
  x @0 :Float64;
  shape :union {
    circle @1 :Float64;
    square :group {
      side @2 :Float64;
    }
  }
}

enum Color { red @0; green @1; }

interface Store extends(Readable) {
  get @0 (id :UInt32) -> (point :Point);
  struct Inner {}
}
"))

(ert-deftest capnp2-indent-offset ()
  "`capnp2-indent-offset' controls block and continuation indentation."
  (let ((capnp2-indent-offset 4))
    (capnp2-test--check "\
struct A {
    b :group {
        c @0 :Int32;
    }
    d @1 :Text
            = \"x\";
}
")))

(ert-deftest capnp2-indent-continuation ()
  "Statements spanning lines get a double offset."
  (capnp2-test--check "\
struct A {
  aliasInner @12 :TestGenerics(TestAllTypes, TestAnyPointer).AliasInner
      = (foo = (int16Field = 123));
  s16s8s64s8Set @0 :TestUnion =
      (union0 = (u0f0s16 = 321), union1 = (u1f0s8 = 123),
       union3 = (u3f0s8 = 55));
  field @1 :Text
      $Cxx.name(\"other\");
}

struct B
{
  c @0 :Int32;
}
"))

(ert-deftest capnp2-indent-method-signature ()
  "Parameters align after the paren, `->' aligns with the ordinal."
  (capnp2-test--check "\
interface HttpService {
  request @1 (request :HttpRequest, context :ClientRequestContext)
          -> (requestBody :ByteStream);
  connect @2 (host :Text, headers :List(HttpHeader), down :ByteStream,
              context :ConnectClientRequestContext, settings :ConnectSettings)
          -> (up :ByteStream);
  getSubstream @2 (callback :SubstreamCallback,
                   limit :UInt64 = 0xffffffffffffffff) -> (substream :ByteStream);
  # Doc comment after a method.
  call @3 (
      a :Int32,
      b :Text
  ) -> ();
}
"))

(ert-deftest capnp2-indent-const-literals ()
  "Struct and list literals in constants and defaults."
  (capnp2-test--check "\
const derivedConstant :TestAllTypes = (
    uInt32Field = .globalInt,
    structField = (
        textField = \"nested\",
        structField = (textField = \"really nested\")),
    structList = [
        (textField = \"x \" \"structlist\"
                     \" 1\"),
        (textField = \"x structlist 2\")],
    # A comment inside a literal.
    enumList = [qux, bar, grault]
);

struct S {
  structList @31 : List(TestAllTypes) = [
      (textField = \"structlist 1\"),
      (textField = \"structlist 2\")];
}
"))

(ert-deftest capnp2-indent-annotations ()
  "Multi-line annotation values."
  (capnp2-test--check "\
struct Foo $json.discriminator(
    name = \"type\",
    valueName = \"value\") {
  bar @0 :Text $json.name(\"b\")
      $Cxx.allowCancellation;
  baz @1 :Int32 $annot(a = 1,
                       b = [1, 2,
                            3]);
}
"))

(ert-deftest capnp2-indent-backtick-strings ()
  "Consecutive backtick lines line up; their content is a string."
  (capnp2-test--check "\
const blockText :Text =
    `foo bar baz
    `\"qux\" `corge` 'grault' # not a comment ;
    \"regular\\\"quoted\\\"line\"
    `garply\\nwaldo\\tfred
    ;

const inline :Text = `first line
                     `second line
    ;

struct After {
  a @0 :Int32;
}
"))

(ert-deftest capnp2-indent-comments ()
  "Comment lines indent like the code around them."
  (capnp2-test--check "\
# File comment.

struct Node {
  # Doc comment for Node.

  id @0 :UInt64;
  # Doc comment for id.

  # Comment before a field.
  name @1 :Text;  # Trailing comment.
  # Last comment in the block.
}
# Comment after a block.
"))

(ert-deftest capnp2-indent-incomplete-input ()
  "Unfinished code still indents sensibly."
  (dolist (case '(("struct A {\nb @0 :Int32;\nc :group {\nd @1 :Text;\n"
                   . "struct A {\n  b @0 :Int32;\n  c :group {\n    d @1 :Text;\n")
                  ("struct A {\nfoo @0 (a :Int32,\nb :Text"
                   . "struct A {\n  foo @0 (a :Int32,\n          b :Text")
                  ("struct A {\nb @0 :List(Int32) =\n"
                   . "struct A {\n  b @0 :List(Int32) =\n")
                  ("const c :T = (\na = 1,\nb = [\n"
                   . "const c :T = (\n    a = 1,\n    b = [\n")
                  ("}\n}\nstruct A {}\n" . "}\n}\nstruct A {}\n")))
    (should (equal (capnp2-test--reindent (car case)) (cdr case))))
  (capnp2-test--with-buffer "struct A {\n  b @0 :Int32 =\n"
    (goto-char (point-max))
    (indent-according-to-mode)
    (should (= (current-column) 6)))
  (capnp2-test--with-buffer "struct A {\n  b @0 :Text = \"unterminated\nc @1"
    (goto-char (point-max))
    (indent-according-to-mode)
    (should (= (current-indentation) 6))))

(ert-deftest capnp2-indent-narrowing ()
  "Indentation in a narrowed buffer matches the widened buffer."
  (let ((text "struct A {\n  b :group {\n    c @0 (x :Int32,\n          y :Text);\n  }\n}\n"))
    (capnp2-test--with-buffer (replace-regexp-in-string "^ +" "" text)
      (dolist (line '(2 3 4 5))
        (goto-char (point-min))
        (forward-line (1- line))
        (save-restriction
          (narrow-to-region (line-beginning-position) (line-end-position))
          (indent-according-to-mode)))
      (should (equal (buffer-string) text)))))

(ert-deftest capnp2-indent-read-only ()
  "Read-only buffers signal an error only when a change is needed."
  (capnp2-test--with-buffer "struct A {\n  b @0 :Int32;\nc @1 :Int32;\n}\n"
    (setq buffer-read-only t)
    (forward-line 1)
    (should (progn (indent-according-to-mode) t))
    (forward-line 1)
    (should-error (indent-according-to-mode) :type 'buffer-read-only)))

(ert-deftest capnp2-indent-electric ()
  "Typing a closing delimiter reindents the line."
  (dolist (case '(("struct A {\n  b @0 :Int32;\n  " ?\} "struct A {\n  b @0 :Int32;\n}")
                  ("const c :T = (\n    a = 1\n    " ?\) "const c :T = (\n    a = 1\n)")
                  ("const c :List(T) = [\n    1\n    " ?\] "const c :List(T) = [\n    1\n]")))
    (capnp2-test--with-buffer (car case)
      (electric-indent-local-mode 1)
      (goto-char (point-max))
      (let ((last-command-event (nth 1 case)))
        (call-interactively #'self-insert-command))
      (should (equal (buffer-string) (nth 2 case)))))
  (capnp2-test--with-buffer ""
    (electric-indent-local-mode 1)
    (dolist (char (string-to-list "struct A {\nfoo @0 (a :Int32,\nb :Text)\n-> ();\n# doc\n}\n"))
      (let ((last-command-event char))
        (if (eq char ?\n)
            (call-interactively #'newline)
          (call-interactively #'self-insert-command))))
    (should (equal (buffer-string) "\
struct A {
  foo @0 (a :Int32,
          b :Text)
      -> ();
  # doc
}
"))))

(ert-deftest capnp2-indent-point-position ()
  "Indenting keeps point on the same text."
  (capnp2-test--with-buffer "struct A {\nfoo @0 :Int32;\n}\n"
    (search-forward "@0")
    (indent-according-to-mode)
    (should (looking-back "  foo @0" (line-beginning-position))))
  (capnp2-test--with-buffer "struct A {\n      foo @0 :Int32;\n}\n"
    (forward-line 1)
    (forward-char 3)
    (indent-according-to-mode)
    (should (looking-at "foo @0"))))

(ert-deftest capnp2-indent-idempotent-on-example ()
  "The bundled example reindents unchanged."
  (let ((files (list (expand-file-name "examples/point.capnp"
                                       (file-name-directory
                                        (locate-library "capnp2-mode"))))))
    (dolist (file files)
      (let ((text (with-temp-buffer (insert-file-contents file) (buffer-string))))
        (should (equal (capnp2-test--reindent text) text))
        (should (equal (capnp2-test--reindent text t) text))))))

(ert-deftest capnp2-indent-comment-block-matches-line-by-line ()
  "Comment blocks inside blocks, continuations and lists match line-by-line."
  (let ((text (concat "struct A {\n"
                      (apply #'concat (make-list 50 "# c\n"))
                      "  x @0\n"
                      (apply #'concat (make-list 50 "# cont\n"))
                      "      :List(Int32) = [\n"
                      (apply #'concat (make-list 50 "# in list\n"))
                      "        1,\n"
                      "      ];\n"
                      "}\n")))
    (let ((by-region (capnp2-test--reindent text t))
          (by-line (with-temp-buffer
                     (insert (replace-regexp-in-string "^[ \t]+" "" text))
                     (capnp2-mode)
                     (goto-char (point-min))
                     (while (not (eobp))
                       (indent-according-to-mode)
                       (forward-line 1))
                     (buffer-string))))
      (should (equal by-region by-line)))))

(ert-deftest capnp2-indent-statement-bound-skips-comments-and-strings ()
  "Terminators inside one comment or string cost one `syntax-ppss' call."
  (with-temp-buffer
    (insert "struct A {\n  # " (make-string 500 ?\;) "\n"
            "  x @0 :Text = \"" (make-string 500 ?\;) "\";\n}\n")
    (capnp2-mode)
    (syntax-propertize (point-max))
    (let* ((calls 0)
           (count (lambda (&rest _) (setq calls (1+ calls)))))
      (advice-add 'syntax-ppss :before count)
      (unwind-protect
          (progn
            (goto-char (point-min))
            (search-forward "x @0")
            (should (eq (char-before (capnp2--statement-bound (point) t)) ?\;))
            (should (< calls 10))
            (setq calls 0)
            (should (= (capnp2--statement-bound (point) nil)
                       (save-excursion (goto-char (point-min))
                                       (search-forward "x @0")
                                       (match-beginning 0))))
            (should (< calls 10)))
        (advice-remove 'syntax-ppss count)))))

(ert-deftest capnp2-indent-comment-run-is-linear ()
  "`indent-region' over a run of comment lines does not rescan the run."
  (with-temp-buffer
    (insert "struct A {\n" (apply #'concat (make-list 400 "# c\n"))
            "x @0 :Int32;\n}\n")
    (capnp2-mode)
    (let* ((moved 0)
           (count (lambda (fn &rest args)
                    (let ((from (point)))
                      (prog1 (apply fn args)
                        (setq moved (+ moved (abs (- (point) from)))))))))
      (advice-add 'forward-comment :around count)
      (unwind-protect
          (indent-region (point-min) (point-max))
        (advice-remove 'forward-comment count))
      (should (< moved (* 20 (buffer-size)))))))

;;; capnp2-indent-test.el ends here
