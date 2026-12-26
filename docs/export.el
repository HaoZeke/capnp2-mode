;;; export.el --- Write docs/parity.html and the site HTML -*- lexical-binding: t; -*-

;;; Commentary:

;; Load this file with:
;;
;;   emacs -Q --batch -l docs/export.el
;;
;; from the repository root. It writes docs/parity.html next to the org
;; file, and it writes the other org pages under site/.
;; Non-org file links are copied into site/ at the same relative path.
;; The site copy of SECURITY.md points at docs/parity.html.
;; A verbatim span whose text contains =, or a code span whose text
;; contains ~, is rejected. Org 9.6.15 extends that span through the
;; next marker when the body would end on a space.

;;; Code:

(require 'ox-html)

(setq org-export-with-broken-links nil
      org-confirm-babel-evaluate nil
      org-html-htmlize-output-type nil
      org-html-postamble nil
      org-html-validation-link nil
      org-html-link-org-files-as-html t
      org-export-with-toc t
      org-export-with-author nil
      org-export-with-date nil
      org-export-with-section-numbers nil
      make-backup-files nil
      coding-system-for-write 'utf-8)

(setq default-directory
      (expand-file-name
       ".." (file-name-directory (or load-file-name buffer-file-name))))

(defun capnp2-docs-assert-markup (org-file)
  "Signal an error if a markup span in ORG-FILE contains its own marker."
  (with-temp-buffer
    (insert-file-contents org-file)
    (org-mode)
    (org-element-map (org-element-parse-buffer) '(verbatim code)
      (lambda (element)
        (let* ((value (org-element-property :value element))
               (mark (if (eq (org-element-type element) 'verbatim) ?= ?~)))
          (when (string-match-p (regexp-quote (char-to-string mark)) value)
            (error "Markup span in %s contains %c: %s"
                   org-file mark value)))))))

(defun capnp2-docs-file-link-targets (org-file)
  "Return absolute regular files named by file: links in ORG-FILE."
  (let (targets)
    (with-temp-buffer
      (insert-file-contents org-file)
      (goto-char (point-min))
      (while (re-search-forward "\\[\\[file:\\([^][\n]+\\)\\]" nil t)
        (let* ((raw (match-string 1))
               (path (car (split-string raw "::")))
               (src (expand-file-name path (file-name-directory org-file))))
          (when (file-regular-p src)
            (push src targets)))))
    (nreverse targets)))

(let* ((root default-directory)
       (docs (directory-files (expand-file-name "docs" root) t "\\.org\\'"))
       (orgs (cons (expand-file-name "readme.org" root) docs)))
  (dolist (org orgs)
    (capnp2-docs-assert-markup org)))

(let ((parity (expand-file-name "docs/parity.org" default-directory)))
  (unless (file-exists-p parity)
    (error "Missing %s" parity))
  (with-current-buffer (find-file-noselect parity)
    (org-html-export-to-html)
    (kill-buffer)))

(let* ((root default-directory)
       (site (expand-file-name "site" root))
       (docs (directory-files (expand-file-name "docs" root) t "\\.org\\'"))
       (orgs (cons (expand-file-name "readme.org" root) docs)))
  (dolist (org orgs)
    (let* ((rel (file-relative-name org root))
           (out (expand-file-name
                 (concat (file-name-sans-extension rel) ".html")
                 site)))
      (make-directory (file-name-directory out) t)
      (with-current-buffer (find-file-noselect org)
        (setq buffer-file-coding-system 'utf-8)
        (org-export-to-file 'html out)
        (kill-buffer))))
  (copy-file (expand-file-name "LICENSE" root)
             (expand-file-name "LICENSE" site)
             t)
  (copy-file (expand-file-name "SECURITY.md" root)
             (expand-file-name "SECURITY.md" site)
             t)
  (let ((dest (expand-file-name "examples" site)))
    (make-directory dest t)
    (dolist (file (directory-files (expand-file-name "examples" root) t "\\`[^.]"))
      (when (file-regular-p file)
        (copy-file file
                   (expand-file-name (file-name-nondirectory file) dest)
                   t))))
  (dolist (org orgs)
    (dolist (src (capnp2-docs-file-link-targets org))
      (let ((rel (file-relative-name src root)))
        (when (and (not (string-prefix-p ".." rel))
                   (not (file-name-absolute-p rel))
                   (not (string-match-p "\\.org\\'" rel)))
          (let ((dest (expand-file-name rel site)))
            (make-directory (file-name-directory dest) t)
            (copy-file src dest t))))))
  (let ((security (expand-file-name "SECURITY.md" site)))
    (with-temp-buffer
      (insert-file-contents security)
      (goto-char (point-min))
      (while (search-forward "[docs/parity.org](docs/parity.org)" nil t)
        (replace-match "[docs/parity.html](docs/parity.html)" t t))
      (write-region (point-min) (point-max) security nil 'silent))))

(provide 'export)
;;; export.el ends here
