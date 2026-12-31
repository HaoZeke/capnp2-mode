;;; capnp2-font-lock-test.el --- Font lock tests for capnp2-mode -*- lexical-binding: t; -*-

;;; Commentary:

;; Faces of each Cap'n Proto construct, plus incremental edits and
;; narrowing.

;;; Code:

(require 'ert)
(require 'capnp2-mode)

(defmacro capnp2-font-lock-test--with (text &rest body)
  "Evaluate BODY in a fontified `capnp2-mode' buffer containing TEXT."
  (declare (indent 1))
  `(with-temp-buffer
     (insert ,text)
     (capnp2-mode)
     (font-lock-ensure)
     (goto-char (point-min))
     ,@body))

(defun capnp2-font-lock-test--face-here (needle &optional n)
  "Return the face of the N-th (default first) NEEDLE in this buffer.
Return `mixed' if the characters of NEEDLE have different faces."
  (goto-char (point-min))
  (re-search-forward (concat (if (string-match-p "\\`[[:alnum:]_]" needle) "\\_<" "")
                             (regexp-quote needle)
                             (if (string-match-p "[[:alnum:]_]\\'" needle) "\\_>" ""))
                     nil nil (or n 1))
  (let* ((beg (match-beginning 0))
         (face (get-text-property beg 'face)))
    (if (< (next-single-property-change beg 'face nil (point)) (point))
        'mixed
      face)))

(defun capnp2-font-lock-test--face (text needle &optional n)
  "Return the face of the N-th NEEDLE once TEXT is fontified."
  (capnp2-font-lock-test--with text
    (capnp2-font-lock-test--face-here needle n)))

(defmacro capnp2-font-lock-test--faces (text &rest pairs)
  "Check that each (NEEDLE FACE [N]) in PAIRS holds after fontifying TEXT."
  (declare (indent 1))
  `(capnp2-font-lock-test--with ,text
     ,@(mapcar (lambda (p)
                 `(should (equal (list ,(car p)
                                       (capnp2-font-lock-test--face-here
                                        ,(car p) ,(nth 2 p)))
                                 (list ,(car p) ',(nth 1 p)))))
               pairs)))

(ert-deftest capnp2-font-lock-test-file-id-and-using ()
  (capnp2-font-lock-test--faces
      "@0xa1b2c3d4e5f60718;\nusing Cxx = import \"/capnp/c++.capnp\";\nusing Foo.Bar;\n"
    ("@0xa1b2c3d4e5f60718" capnp2-id-face)
    ("using" capnp2-keyword-face)
    ("Cxx" capnp2-alias-face)
    ("import" capnp2-keyword-face)
    ("\"/capnp" font-lock-string-face)
    ("Foo" capnp2-type-face)
    ("Bar" capnp2-type-face)))

(ert-deftest capnp2-font-lock-test-struct ()
  (capnp2-font-lock-test--faces
      "struct Point @0xb1b2c3d4e5f60718 $Cxx.namespace(\"geo\") {\n  x @0 :Float64 = 1.5;\n  tags @1 :List(Text);\n  next @2 :Point;\n}\n"
    ("struct" capnp2-keyword-face)
    ("Point" capnp2-type-definition-face)
    ("@0xb1b2c3d4e5f60718" capnp2-id-face)
    ("$Cxx.namespace" capnp2-annotation-face)
    ("\"geo\"" font-lock-string-face)
    ("x" capnp2-field-face)
    ("@0" capnp2-ordinal-face)
    ("Float64" capnp2-builtin-type-face)
    ("1.5" capnp2-number-face)
    ("tags" capnp2-field-face)
    ("List" capnp2-builtin-type-face)
    ("Text" capnp2-builtin-type-face)
    ("Point" capnp2-type-face 2)))

(ert-deftest capnp2-font-lock-test-generics ()
  (capnp2-font-lock-test--faces
      "struct Map(Key, Value) {\n  entries @0 :List(Entry);\n  v @1 :Value;\n}\nusing M = Map(Text, AnyList).Entry;\n"
    ("Map" capnp2-type-definition-face)
    ("Key" capnp2-generic-parameter-face)
    ("Value" capnp2-generic-parameter-face)
    ("Entry" capnp2-type-face)
    ("Value" capnp2-type-face 2)
    ("Map" capnp2-type-face 2)
    ("AnyList" capnp2-builtin-type-face)
    ("Entry" capnp2-type-face 2)))

(ert-deftest capnp2-font-lock-test-union-and-group ()
  (capnp2-font-lock-test--faces
      "struct S {\n  union {\n    a @0 :Void;\n  }\n  u :union { b @1 :Bool; }\n  old @2! :union { c @3 :Data; }\n  g :group { d @4 :Int8; }\n}\n"
    ("union" capnp2-keyword-face)
    ("a" capnp2-field-face)
    ("Void" capnp2-builtin-type-face)
    ("u" capnp2-field-face)
    ("union" capnp2-keyword-face 2)
    ("old" capnp2-field-face)
    ("@2!" capnp2-ordinal-face)
    ("group" capnp2-keyword-face)
    ("g" capnp2-field-face)))

(ert-deftest capnp2-font-lock-test-enum ()
  (capnp2-font-lock-test--faces
      "enum Color {\n  red @0;\n  green @1 $Cxx.name(\"g\");\n}\nconst c :Color = green;\n"
    ("enum" capnp2-keyword-face)
    ("Color" capnp2-type-definition-face)
    ("red" capnp2-enumerant-face)
    ("green" capnp2-enumerant-face)
    ("$Cxx.name" capnp2-annotation-face)
    ("green" nil 2)))

(ert-deftest capnp2-font-lock-test-enumerant-annotations ()
  (capnp2-font-lock-test--faces
      "enum E {\n  a @0 $ann;\n  b @1 # note\n    $ann(\"x\");\n  c @2 # note\n    ;\n}\n"
    ("a" capnp2-enumerant-face)
    ("b" capnp2-enumerant-face)
    ("c" capnp2-enumerant-face)
    ("$ann" capnp2-annotation-face 2)))

(ert-deftest capnp2-font-lock-test-interface ()
  (capnp2-font-lock-test--faces
      "interface Store(T) extends(Base, Other.Thing) {\n  get @0 [U] (id :UInt32, opt :Bool = true $hint) -> (value :T);\n  put @1 stream;\n  run @2 Params -> Results;\n}\n"
    ("interface" capnp2-keyword-face)
    ("Store" capnp2-type-definition-face)
    ("T" capnp2-generic-parameter-face)
    ("extends" capnp2-keyword-face)
    ("Base" capnp2-type-face)
    ("Thing" capnp2-type-face)
    ("get" capnp2-method-face)
    ("U" capnp2-generic-parameter-face)
    ("id" capnp2-parameter-face)
    ("UInt32" capnp2-builtin-type-face)
    ("true" capnp2-literal-face)
    ("$hint" capnp2-annotation-face)
    ("->" capnp2-operator-face)
    ("value" capnp2-parameter-face)
    ("T)" mixed)
    ("put" capnp2-method-face)
    ("stream" capnp2-keyword-face)
    ("run" capnp2-method-face)
    ("Params" capnp2-type-face)
    ("Results" capnp2-type-face)))

(ert-deftest capnp2-font-lock-test-annotation-declaration ()
  (capnp2-font-lock-test--faces
      "annotation doc @0xf1b2c3d4e5f60718 (struct, field, *) :Text;\nannotation flag(file) :Void;\n"
    ("annotation" capnp2-keyword-face)
    ("doc" capnp2-annotation-face)
    ("struct" capnp2-annotation-target-face)
    ("field" capnp2-annotation-target-face)
    ("*" capnp2-annotation-target-face)
    ("Text" capnp2-builtin-type-face)
    ("flag" capnp2-annotation-face)
    ("file" capnp2-annotation-target-face)))

(ert-deftest capnp2-font-lock-test-annotation-applications ()
  (capnp2-font-lock-test--faces
      "$Cxx.namespace(\"x\");\nstruct A $foo $bar(1) $Gen(Text).ann(\"v\") {}\n"
    ("$Cxx.namespace" capnp2-annotation-face)
    ("$foo" capnp2-annotation-face)
    ("$bar" capnp2-annotation-face)
    ("1" capnp2-number-face)
    ("$Gen" capnp2-annotation-face)
    ("Text" capnp2-builtin-type-face)
    (".ann" capnp2-annotation-face)))

(ert-deftest capnp2-font-lock-test-constants-and-literals ()
  (capnp2-font-lock-test--faces
      "const a :Float64 = -inf;\nconst b :List(Float32) = [nan, 1e10, -2, 0x1F, 017];\nconst c :Data = 0x\"0a 0b\";\nconst d :S = (x = false, y = void, z = .other);\nconst e :Text = embed \"f.txt\";\n"
    ("const" capnp2-keyword-face)
    ("a" capnp2-constant-face)
    ("inf" capnp2-literal-face)
    ("nan" capnp2-literal-face)
    ("1e10" capnp2-number-face)
    ("2" capnp2-number-face)
    ("0x1F" capnp2-number-face)
    ("017" capnp2-number-face)
    ("0x\"" mixed)
    ("0x" capnp2-number-face)
    ("x =" mixed)
    ("x" capnp2-field-face)
    ("false" capnp2-literal-face)
    ("void" capnp2-literal-face)
    ("other" nil)
    ("embed" capnp2-keyword-face)))

(ert-deftest capnp2-font-lock-test-keywords-only-as-keywords ()
  (capnp2-font-lock-test--faces
      "struct S {\n  struct @0 :Text;\n  union @1 :Bool;\n  const @2 :Int8 = 1;\n  true @3 :Bool;\n  stream @4 :Data;\n}\n"
    ("struct" capnp2-field-face 2)
    ("union" capnp2-field-face)
    ("const" capnp2-field-face)
    ("true" capnp2-field-face)
    ("stream" capnp2-field-face))
  (should (eq (capnp2-font-lock-test--face "struct S { x @0 :Text = \"struct\"; }\n"
                                           "struct" 2)
              'font-lock-string-face))
  (should (eq (capnp2-font-lock-test--face "# struct Foo\n" "struct")
              'font-lock-comment-face)))

(ert-deftest capnp2-font-lock-test-identifiers-not-painted ()
  (should (null (capnp2-font-lock-test--face "const x :Foo = bar;\n" "bar")))
  (should (null (capnp2-font-lock-test--face "struct S { x @0 :Int32 = foo; }\n" "foo")))
  (should (null (capnp2-font-lock-test--face "Int32 x1;\n" "x1"))))

(ert-deftest capnp2-font-lock-test-multiline-statement ()
  (capnp2-font-lock-test--faces
      "interface I {\n  call @0 (\n    a :Text,\n    b :Int8\n  ) -> (\n    c :Bool\n  );\n}\n"
    ("call" capnp2-method-face)
    ("a :" mixed)
    ("a" capnp2-parameter-face)
    ("Int8" capnp2-builtin-type-face)
    ("c" capnp2-parameter-face)))

(ert-deftest capnp2-font-lock-test-incremental-edit ()
  (capnp2-font-lock-test--with "struct S {\n  foo @0\n    :Bar;\n}\n"
    (should (eq (capnp2-font-lock-test--face-here "Bar") 'capnp2-type-face))
    (should (eq (capnp2-font-lock-test--face-here "foo") 'capnp2-field-face))
    ;; Turn the field head into an enumerant-like line: the type on the
    ;; following line must be refontified when only the head line is.
    (goto-char (point-min))
    (search-forward "foo @0")
    (insert ";")
    (font-lock-fontify-region (line-beginning-position) (line-end-position))
    (should (eq (capnp2-font-lock-test--face-here "foo") 'capnp2-enumerant-face))
    (should (null (capnp2-font-lock-test--face-here "Bar")))
    ;; And back, fontifying only the second line.
    (goto-char (point-min))
    (search-forward "@0;")
    (delete-char -1)
    (forward-line 1)
    (font-lock-fontify-region (line-beginning-position) (line-end-position))
    (should (eq (capnp2-font-lock-test--face-here "foo") 'capnp2-field-face))
    (should (eq (capnp2-font-lock-test--face-here "Bar") 'capnp2-type-face))))

(ert-deftest capnp2-font-lock-test-incremental-quote ()
  (capnp2-font-lock-test--with "const a :Text = \"x;\nstruct Foo {}\n"
    (should (eq (capnp2-font-lock-test--face-here "struct") 'capnp2-keyword-face))
    (should (eq (capnp2-font-lock-test--face-here "Foo") 'capnp2-type-definition-face))
    (goto-char (point-min))
    (search-forward "\"x")
    (insert "\"")
    (font-lock-ensure)
    (should (eq (capnp2-font-lock-test--face-here "\"x\"") 'font-lock-string-face))
    (should (eq (capnp2-font-lock-test--face-here "struct") 'capnp2-keyword-face))))

(ert-deftest capnp2-font-lock-test-narrowing ()
  (capnp2-font-lock-test--with "struct S {\n  x @0 :Text;\n  y @1 :Foo;\n}\n"
    (search-forward "y @1")
    (narrow-to-region (line-beginning-position) (line-end-position))
    (font-lock-unfontify-region (point-min) (point-max))
    (font-lock-fontify-region (point-min) (point-max))
    (should (eq (capnp2-font-lock-test--face-here "y") 'capnp2-field-face))
    (should (eq (capnp2-font-lock-test--face-here "Foo") 'capnp2-type-face))
    (widen)
    (should (eq (capnp2-font-lock-test--face-here "x") 'capnp2-field-face))))

(ert-deftest capnp2-font-lock-test-face-fallback ()
  (should (eq (capnp2--face 'capnp2-no-such-face 'font-lock-constant-face)
              'font-lock-constant-face))
  (should (eq (capnp2--face 'capnp2-no-such-face) 'default))
  (should (facep 'capnp2-number-face))
  (should (memq (face-attribute 'capnp2-number-face :inherit)
                '(font-lock-number-face font-lock-constant-face))))

(ert-deftest capnp2-font-lock-test-reference-schemas ()
  (let ((dir (expand-file-name "examples" (file-name-directory
                                           (locate-library "capnp2-mode")))))
    (dolist (file (directory-files dir t "\\.capnp\\'"))
      (with-temp-buffer
        (insert-file-contents file)
        (capnp2-mode)
        (font-lock-ensure)
        (should (text-property-any (point-min) (point-max)
                                   'face 'capnp2-field-face))))))

(ert-deftest capnp2-font-lock-test-import-annotation ()
  (capnp2-font-lock-test--with
      "@0x8000000000000001;\n$import \"/capnp/c++.capnp\".namespace(\"capnp\");\nstruct Foo $import \"/capnp/c++.capnp\".name(\"Bar\") $other(true) {}\n"
    (should (eq (capnp2-font-lock-test--face-here "import") 'capnp2-keyword-face))
    (should (eq (capnp2-font-lock-test--face-here "namespace") 'capnp2-annotation-face))
    (should (eq (capnp2-font-lock-test--face-here "name") 'capnp2-annotation-face))
    (should (eq (capnp2-font-lock-test--face-here "other") 'capnp2-annotation-face))
    (should (eq (capnp2-font-lock-test--face-here "true") 'capnp2-literal-face))))

(ert-deftest capnp2-font-lock-test-import-embed-values ()
  (capnp2-font-lock-test--with
      "enum Action {\n  embed @0;\n  import @1;\n}\nconst a :Action = embed;\nstruct Foo {\n  x @0 :Action = import;\n  y @1 :Int32;\n}\n"
    (search-forward "= ")
    (should (null (get-text-property (point) 'face)))
    (should (eq (capnp2-font-lock-test--face-here "struct") 'capnp2-keyword-face))
    (should (eq (capnp2-font-lock-test--face-here "Foo") 'capnp2-type-definition-face))
    (search-forward "= ")
    (should (null (get-text-property (point) 'face)))
    (should (eq (capnp2-font-lock-test--face-here "y") 'capnp2-field-face))))

;;; capnp2-font-lock-test.el ends here
