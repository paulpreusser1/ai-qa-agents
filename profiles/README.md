# Profiles: which app instance a session talks to

A profile is a small set of non-secret settings for one app instance: URLs, login form, design
tokens, and (optionally) the stack-guard values for a machine that runs two stacks. `default` is
the one every machine needs; others are optional.

| File | Purpose | Committed |
|---|---|---|
| `profiles/default.env.example` | template; copy to `profiles/default.env` and edit | yes |
| `profiles/<name>.env` | the profile: `KEY=VALUE` lines, no `export`, no quotes, absolute paths, no secrets, no empty values (comment a line out instead) | no |
| `profiles/<name>.local.env` | optional per-machine overlay, e.g. `STACK_GUARD_*` values | no |
| `profiles/<name>.settings.json` | `{"env":{"APP_PROFILE":"<name>"}}`, for a one-off session on that profile | no |
| `~/.claude.env` | secrets of the `default` profile: `APP_USERNAME`, `APP_PASSWORD`, `APP_API_TOKEN` (every line starts with `export`) | outside the repo |
| `~/.claude.env.<name>` (mode 600) | the same secrets for profile `<name>` | outside the repo |
| `.claude/settings.local.json` | `"env": {"APP_PROFILE": "<name>"}` makes `<name>` this machine's default | no |

The variables are listed in `profiles/default.env.example`; the full table is in the README.

## Starting a session

```bash
claude                                            # the machine's default profile
claude --settings profiles/staging.settings.json  # one session on another profile
```

The profile has to be in the environment before `claude` starts, because the playwright server
in `.mcp.json` picks its cookie file from `APP_PROFILE` when it is spawned and the hooks read
it from their own environment. A settings `env` value reaches both; a plain
`APP_PROFILE=staging claude` is overridden by `settings.local.json`, so use the `--settings`
file for a one-off.

## What loads it

- `scripts/profile-load.sh` (SessionStart hook) exports the profile's values to every Bash call
  and prints one `Profile:` banner. A missing `profiles/<name>.env` only prints a hint.
- `scripts/app-login.sh` reads the same file (when run by hand) and writes one cookie file per
  profile, `.claude/.auth/app-storage.<name>.json`, which the playwright server loads. Two
  profiles never overwrite each other's session. For a non-default profile it takes
  `APP_USERNAME` / `APP_PASSWORD` from `~/.claude.env.<name>`, even when the shell already has
  the default user's values.
- `scripts/knowledge/stack-guard.py` (PreToolUse hook) reads the profile itself, because hook
  processes do not receive the SessionStart exports.

Login modes (`APP_LOGIN_MODE`): `form` posts the credentials to `APP_LOGIN_URL`; `manual` means
you save the storage state once with `npx playwright codegen --save-storage=...`; `none` skips
login.

## Stack guard

Only needed when two stacks of the app run on one machine (see `docs/parallel-dev-envs.md`).
With `STACK_GUARD_PROTECT` set, a Bash command is refused when it names a container, network or
loopback port of the other stack, or runs a bulk Docker command that would hit both. It is a
name-and-port guard, not a sandbox. With `STACK_GUARD_PROTECT` unset the guard does nothing.
