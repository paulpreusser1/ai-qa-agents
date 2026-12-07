# Codebase Reference (template: fill in for your app)

Used by `root-cause-analysis` and `bug-fix-analyse` to navigate `$APP_SRC_PATH` without
exploring the filesystem. Replace every `<fill in>`. Keep it short: concept names, directory
patterns and conventions, not full file listings. Everything here is a hint; code wins.
`config/app.md` "Code layout" may hold the same information; keep the two consistent.

---

## API entry points

| API surface | Base URL | Where the handlers live |
|---|---|---|
| <fill in> | <fill in> | <fill in> |

Route pattern: <fill in, e.g. `/api/{resource}/{action}`>

---

## Service and data-access locations

| Concept | Path pattern |
|---|---|
| Services / business logic | <fill in> |
| Data access (repositories, queries) | <fill in> |
| Background jobs | <fill in> |

---

## Frontend location

Components, stores and API-call construction live in: <fill in>.
A console error's source-mapped path resolves somewhere under it.

---

## Key patterns to look for

Generic patterns worth checking on every investigation (add your own below).

- **Delete-then-insert:** a save deletes all child records of a parent, then inserts only
  those present in the payload. Siblings missing from the payload are silently lost. Look in
  save/update methods of the data-access layer.
- **Shared state construction:** a save payload is built from a shared state object. If only
  one entity type is active at save time, the others arrive empty or null. Look in store
  actions and form submit handlers.
- **Silent 200:** the backend answers success even though data was overwritten, and logs no
  exception. Visible in evidence as a 200 response plus an empty server error log.
- <fill in: patterns specific to your codebase>

---

## Tech stack

- Language and framework: <fill in>
- Data access (ORM, raw SQL, query builder): <fill in>
- Error response conventions (validation, malformed input, silent paths): <fill in>
- Where the schema or migrations live: <fill in>
