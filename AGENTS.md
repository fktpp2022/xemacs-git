## Agent skills

### Issue tracker

Issues live as GitHub issues in `fktpp2022/xemacs-git`, managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five-role vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: root `GLOSSARY.md` and `docs/adr/`. See `docs/agents/domain.md`.

### Coding standards

`CODING_STANDARDS.md` is read at review, not while implementing.

### GUI probes

Driving a GUI XEmacs from a script -- a `-l` probe, or a gate under `ctest -L gui`: see `docs/agents/gui-xemacs-probes.md`.

### Dynamic modules

Building and loading `modules/*` (generated init sources, symbol export, `config-values.el`, build-tree `module-load-path`): see `docs/agents/modules.md`.

### Shell

Commands run under zsh here: quote a glob (`'*.elc'`), because one that matches nothing aborts the whole command with `no matches found`.

### Environment Gotcha: load-path shadowing

When running tests that rely on loading specific repo source files (`.el`), be aware that installed packages in the `xemacs-packages` tree (e.g., `fsf-compat/cl-lib.elc`) may shadow local sources. If a test depends on a file being loaded as a lexical closure from source, pin the build `lisp/` directory to the front of `load-path` in the test setup.
