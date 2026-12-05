# Vendored design libraries

Copied unchanged from their npm packages; `scripts/panel-server.py` reads them and puts them inside the page's `<style>`, so the page loads nothing from outside and its CSP stays as it is.
Each folder keeps its licence.

| Folder | Package | Files |
|---|---|---|
| `open-props/` | `open-props` 1.7.23 (MIT) | `fonts`, `sizes`, `borders`, `shadows` (`.min.css`): spacing, type, radius and shadow tokens |
| `radix-colors/` | `@radix-ui/colors` 3.0.0 (MIT) | `slate`, `indigo`, `amber`, `grass`, `tomato`, each with its `-dark` file |
| `lucide/` | `lucide-static` 1.88.0 (ISC) | none: the icons the page uses are drawn inline in `panel/index.html` from its shapes |

Radix's dark files switch on a `.dark` class; the server wraps them in `@media (prefers-color-scheme: dark)` with that selector read as `:root`.
To update one, replace its files from the same package and keep the names.
