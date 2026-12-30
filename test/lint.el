;;; lint.el --- Run checkdoc and package-lint on capnp2-mode.el -*- lexical-binding: t; -*-

;;; Commentary:

;; emacs -Q --batch -l test/lint.el -f capnp2-lint-batch
;;
;; Installs package-lint from MELPA into .elpa/ on first use, then runs
;; checkdoc and package-lint on capnp2-mode.el.  Any message fails.

;;; Code:

(require 'package)
(require 'checkdoc)

(defvar package-lint-main-file)
(defvar package-lint-batch-fail-on-warnings)
(declare-function package-lint-batch-and-exit-1 "package-lint")

(defun capnp2-lint-batch ()
  "Run checkdoc and package-lint on capnp2-mode.el and exit."
  (setq package-user-dir (expand-file-name (format ".elpa/%s" emacs-version))
        package-archives '(("gnu" . "https://elpa.gnu.org/packages/")
                           ("melpa" . "https://melpa.org/packages/")))
  (package-initialize)
  (unless (package-installed-p 'package-lint)
    (package-refresh-contents)
    (package-install 'package-lint))
  (require 'package-lint)
  (checkdoc-file "capnp2-mode.el")
  (let ((warnings (get-buffer "*Warnings*")))
    (when (and warnings (> (buffer-size warnings) 0))
      (message "checkdoc:\n%s" (with-current-buffer warnings (buffer-string)))
      (kill-emacs 1)))
  (setq package-lint-main-file "capnp2-mode.el"
        package-lint-batch-fail-on-warnings t)
  (kill-emacs (if (package-lint-batch-and-exit-1 '("capnp2-mode.el")) 0 1)))

;;; lint.el ends here
