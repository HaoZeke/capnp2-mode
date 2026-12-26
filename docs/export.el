;;; export.el --- Write docs/parity.html from docs/parity.org -*- lexical-binding: t; -*-

;;; Commentary:

;; Load this file with:
;;
;;   emacs -Q --batch -l docs/export.el
;;
;; from the repository root. It writes docs/parity.html next to the org file.

;;; Code:

(require 'ox-html)

(setq org-export-with-broken-links nil
      org-confirm-babel-evaluate nil
      org-html-htmlize-output-type nil)

(let* ((dir (file-name-directory (expand-file-name load-file-name)))
       (org (expand-file-name "parity.org" dir)))
  (unless (file-exists-p org)
    (error "Missing %s" org))
  (find-file org)
  (org-html-export-to-html)
  (kill-buffer))

(provide 'export)
;;; export.el ends here
