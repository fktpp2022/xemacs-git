;;; menubar-first-open-setup.el --- gate setup: drop the -no-init-file button

;; The menubar first-open gate clicks every top-level menubar item, which
;; is only safe when they are all menus.  With -no-init-file,
;; `init-menubar-at-startup' adds a "Load init files" button whose click
;; loads the user's init file; remove it so the menubar holds just the
;; nine standard menus.

(delete-menu-item '("%_Load init files"))
