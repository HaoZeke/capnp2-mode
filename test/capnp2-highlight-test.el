;;; capnp2-highlight-test.el --- ERT for capnp2-mode highlighting -*- lexical-binding: t; -*-

;;; Commentary:

;; Face checks for capnp2-mode. Run from the repository root:
;;
;;   emacs -Q --batch -L . -l test/capnp2-highlight-test.el -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'capnp2-mode)

(defconst capnp2-test-sample-file
  (expand-file-name "highlight-sample.capnp2"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defconst capnp2-test-source-file
  (expand-file-name "capnp2-mode.el"
                    (locate-dominating-file capnp2-test-sample-file "capnp2-mode.el")))

(defun capnp2-test--face-at (token)
  "Return the face at the start of the first whole-word TOKEN."
  (goto-char (point-min))
  (re-search-forward (concat "\\_<" (regexp-quote token) "\\_>"))
  (get-text-property (match-beginning 0) 'face))

(defun capnp2-test--with-sample (fn)
  "Fontify the sample and call FN with point at the start."
  (with-temp-buffer
    (insert-file-contents capnp2-test-sample-file)
    (capnp2-mode)
    (setq font-lock-support-mode nil)
    (setq case-fold-search nil)
    (font-lock-mode 1)
    (font-lock-ensure)
    (goto-char (point-min))
    (funcall fn)))

(ert-deftest capnp2-lists-match-the-mode ()
  (should (equal capnp2-keywords
                 '("struct" "enum" "interface" "union" "import"
                   "using" "const" "annotation" "extends" "in"
                   "of" "on" "as" "with" "from" "fixed")))
  (should (equal capnp2-builtins
                 '("union" "group" "Void" "Bool" "Int8" "Int16"
                   "Int32" "Int64" "UInt8" "UInt16" "UInt32"
                   "UInt64" "Float32" "Float64" "Text" "Data"
                   "AnyPointer" "AnyStruct" "Capability" "List")))
  (should (equal capnp2-constants '("true" "false" "inf")))
  (should (equal capnp2-annotation-targets
                 '("file" "struct" "field" "union" "group" "enum" "enumerant"
                   "interface" "method" "param" "annotation" "const" "*")))
  (should (eq (get 'capnp2-mode 'derived-mode-parent) 'c-mode)))

(ert-deftest capnp2-auto-mode-is-capnp2-suffix ()
  (let ((pattern (car (rassoc 'capnp2-mode auto-mode-alist))))
    (should (stringp pattern))
    (should (string-match-p pattern "foo.capnp2"))
    (should-not (string-match-p pattern "foo.capnp"))
    (should-not (string-match-p pattern "foo.capnp2.bak")))
  (with-temp-buffer
    (setq buffer-file-name (expand-file-name "x.capnp2" temporary-file-directory))
    (set-auto-mode)
    (should (eq major-mode 'capnp2-mode)))
  (with-temp-buffer
    (setq buffer-file-name (expand-file-name "x.capnp" temporary-file-directory))
    (set-auto-mode)
    (should-not (eq major-mode 'capnp2-mode))))

(ert-deftest capnp2-c-mode-hook-runs ()
  (let* ((ran 0)
         (hook (lambda () (setq ran (1+ ran)))))
    (add-hook 'c-mode-hook hook)
    (unwind-protect
        (with-temp-buffer
          (capnp2-mode)
          (should (= ran 1))
          (should (eq major-mode 'capnp2-mode))
          (should (eq indent-line-function 'c-indent-line))
          (should (equal comment-start "# "))
          (should (equal comment-end ""))
          (should (eq (char-syntax ?#) ?<))
          (should (eq (char-syntax ?\") ?\"))
          (should (eq (char-syntax ?`) ?.)))
      (remove-hook 'c-mode-hook hook))))

(ert-deftest capnp2-comment-region-uses-hash ()
  (with-temp-buffer
    (capnp2-mode)
    (insert "name @0 :Text;")
    (comment-region (point-min) (point-max))
    (should (string-prefix-p "# " (buffer-string)))))

(ert-deftest capnp2-source-starts-no-process ()
  (with-temp-buffer
    (insert-file-contents capnp2-test-source-file)
    (dolist (name '("call-process" "start-process" "make-process" "shell-command"))
      (goto-char (point-min))
      (should-not (search-forward name nil t)))))

(ert-deftest capnp2-highlight-sample-faces ()
  (capnp2-test--with-sample
   (lambda ()
     (search-forward "@0xdbb9ad1f14bf0b36")
     (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-constant-face))
     (should (eq (get-text-property (1- (match-end 0)) 'face) 'font-lock-constant-face))
     (should (null (get-text-property (match-end 0) 'face)))

     (goto-char (point-min))
     (search-forward "@0 ")
     (should (null (get-text-property (match-beginning 0) 'face)))
     (should (eq (get-text-property (1+ (match-beginning 0)) 'face) 'font-lock-constant-face))

     (should (eq (capnp2-test--face-at "struct") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "PhoneNumber") 'font-lock-variable-name-face))
     (should (eq (capnp2-test--face-at "Text") 'font-lock-type-face))
     (should (eq (capnp2-test--face-at "Int32") 'font-lock-type-face))
     (should (eq (capnp2-test--face-at "true") 'font-lock-constant-face))
     (should (eq (capnp2-test--face-at "nan") 'font-lock-variable-name-face))
     (should (eq (capnp2-test--face-at "void") 'font-lock-variable-name-face))
     (should (eq (capnp2-test--face-at "Void") 'font-lock-type-face))
     (should (eq (capnp2-test--face-at "List") 'font-lock-type-face))
     (should (eq (capnp2-test--face-at "AnyList") 'font-lock-variable-name-face))
     (should (eq (capnp2-test--face-at "union") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "group") 'font-lock-type-face))
     (should (eq (capnp2-test--face-at "interface") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "extends") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "stream") 'font-lock-variable-name-face))
     (should (eq (capnp2-test--face-at "import") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "embed") 'font-lock-variable-name-face))
     (should (eq (capnp2-test--face-at "fixed") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "in") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "of") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "as") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "with") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "from") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "on") 'font-lock-keyword-face))
     (should (eq (capnp2-test--face-at "bulk") 'font-lock-variable-name-face))
     (should (eq (capnp2-test--face-at "realtime") 'font-lock-variable-name-face))
     (should (eq (capnp2-test--face-at "field") 'font-lock-variable-name-face))
     (should (eq (capnp2-test--face-at "namespace") 'font-lock-variable-name-face))

     (goto-char (point-min))
     (search-forward "\"hello # there\"")
     (let ((hash (search-backward "#")))
       (should (eq (get-text-property hash 'face) 'font-lock-string-face)))

     (goto-char (point-min))
     (search-forward "# comment ")
     (should (eq (get-text-property (point) 'face) 'font-lock-comment-face))

     (goto-char (point-min))
     (search-forward "`line # inside`")
     (goto-char (match-beginning 0))
     (search-forward "#")
     (should (eq (get-text-property (1- (point)) 'face) 'font-lock-comment-delimiter-face))
     (search-forward "inside")
     (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-comment-face))

     (goto-char (point-min))
     (search-forward "1.5e-3")
     (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-constant-face))
     (should (null (get-text-property (1+ (match-beginning 0)) 'face)))

     (goto-char (point-min))
     (search-forward "1.5;")
     (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-constant-face))
     (should (null (get-text-property (1+ (match-beginning 0)) 'face)))
     (should (eq (get-text-property (+ 2 (match-beginning 0)) 'face) 'font-lock-constant-face))

     (goto-char (point-min))
     (search-forward "0xFF")
     (should (null (get-text-property (match-beginning 0) 'face)))

     (goto-char (point-min))
     (search-forward "1e10")
     (should (null (get-text-property (match-beginning 0) 'face)))

     (goto-char (point-min))
     (search-forward "42;")
     (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-constant-face))

     (goto-char (point-min))
     (search-forward "$foo(\"bar\")")
     (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-preprocessor-face))

     (goto-char (point-min))
     (search-forward "$foo;")
     (should (null (get-text-property (match-beginning 0) 'face)))

     (goto-char (point-min))
     (search-forward "$bar()")
     (should (null (get-text-property (match-beginning 0) 'face)))

     (goto-char (point-min))
     (search-forward "$foo(bar)")
     (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-preprocessor-face))
     (goto-char (match-beginning 0))
     (search-forward "bar")
     (should (eq (get-text-property (match-beginning 0) 'face) 'font-lock-variable-name-face))

     (goto-char (point-min))
     (search-forward "$Cxx")
     (should (null (get-text-property (match-beginning 0) 'face)))

     (goto-char (point-min))
     (search-forward "baz(*")
     (should (null (get-text-property (point) 'face)))

     (goto-char (point-min))
     (while (not (eobp))
       (should-not (eq (get-text-property (point) 'face) 'font-lock-builtin-face))
       (goto-char (1+ (point)))))))

(ert-deftest capnp2-long-buffer-fontifies ()
  (with-temp-buffer
    (capnp2-mode)
    (let ((line "struct Name { value @0 :List(Text) = \"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\"; }\n"))
      (dotimes (_ 2000) (insert line)))
    (setq font-lock-support-mode nil)
    (font-lock-mode 1)
    (let ((t0 (float-time)))
      (font-lock-ensure)
      (should (< (- (float-time) t0) 5.0)))))

(ert-deftest capnp2-nested-parens-fontify ()
  (with-temp-buffer
    (capnp2-mode)
    (insert "const x :Text = ")
    (insert (make-string 200 ?\())
    (insert "\"a\"")
    (insert (make-string 200 ?\)))
    (insert ";\n")
    (setq font-lock-support-mode nil)
    (font-lock-mode 1)
    (let ((t0 (float-time)))
      (font-lock-ensure)
      (should (< (- (float-time) t0) 2.0)))))

(provide 'capnp2-highlight-test)
;;; capnp2-highlight-test.el ends here
