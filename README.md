# AI QA Agents

AI QA agent workflows for any web app, built on [Claude Code](https://claude.com/claude-code).
A Jira ticket goes in; a tested, documented review comes out, with the findings written back to
the ticket. The workflows are plain markdown commands and skills, so you can read them, change
them and make them fit your project.

This repository lives **outside** your app's repository. It holds the commands (the workflows),
the skills they call, the hooks and the configuration. Your app stays untouched, and nothing
here is ever committed to it. Knowledge the agents learn along the way goes to a second
repository, [`ai-qa-agents-kb`](https://github.com/<owner>/ai-qa-agents-kb), which you clone
next to this one.

## The core QA loop

`/qa-review PROJ-123` walks one ticket through the same loop every time:

1. **Read the Jira ticket**: description, acceptance criteria, linked designs.
2. **Diff analysis**: what changed on the branch, using local git only.
3. **Read the pull request**: description, review comments, files touched (`gh`).
4. **Regression scope**: trace changed and deleted code to find what else could break.
5. **Test plan**: acceptance criteria + diff + regression scope become scenarios.
6. **Execute**: the agent drives the running app in a browser, scenario by scenario, with an
   exploratory mindset (it looks for where the feature breaks, not for confirmation).
7. **Report**: findings with severity, evidence and screenshots.
8. **Write back to Jira**: the report and artifacts are attached to the ticket.

Diff analysis and regression scope (steps 2 and 4) **run by default**. They need your app's
source checkout (`APP_SRC_PATH`); when it is unset or the branch cannot be diffed, the review
still runs and the report says the diff was skipped and why.

```
/qa-review PROJ-123             # full loop, diff + regression scope included
/qa-review PROJ-123 --no-diff   # skip diff + regression scope for this run
/qa-review PROJ-123 --diff      # force them on for this run (when you made them opt-in)
```

**Turn it back into opt-in:** set `QA_REVIEW_DIFF_DEFAULT=off` in your profile
(`profiles/default.env`) and restart Claude Code. Then only `--diff` runs the two steps. Every
run prints one preflight line saying which mode is active and why, e.g.
`Diff analysis: on (default; --no-diff to skip)`.

## Commands

| Command | What it does |
|---|---|
| `/qa-review PROJ-123` | The core loop above, diff analysis and regression scoping included by default. `--no-diff` skips them for one run, `--diff` forces them on (see `QA_REVIEW_DIFF_DEFAULT`); `--no-jira` writes nothing to the ticket. |
| `/qa-review-design PROJ-123` | Design fidelity review: compares the implementation with the Figma frames (computed CSS against design tokens, screenshots against exports). Needs the `figma` MCP server. |
| `/create-test-cases PROJ-123` | Writes a test plan from the ticket before development starts and attaches it to the ticket. Never opens a browser. Unlike `/qa-review`, diff analysis here stays opt-in: add `--diff`. |
| `/bug-report` | Interview, local reproduction, evidence capture and root-cause analysis; ends in a Jira bug ticket you confirm before it is filed. `--external` is for client-reported issues. |
| `/bug-fix PROJ-123` | Takes a filed bug ticket, runs independent codebase analyses, reaches a fix plan, implements it on a branch and opens a pull request. `--target-branch <name>` picks the base branch. |
| `/kb-maintain` | Re-verifies knowledge-base facts that can go stale against your source checkout. |

Each file in `commands/` documents its own arguments and steps. Skills live in
`.claude/skills/<name>/SKILL.md`; each does one job (`jira-read`, `diff-analyse`,
`regression-scope`, `test-plan-generate`, `app-navigate`, `functional-test`, `evidence-gather`,
`jira-attach`, ...).

## Setup

### Prerequisites

- Claude Code, installed and signed in: `npm install -g @anthropic-ai/claude-code`, then `claude`.
- Node.js 18+, Python 3, `jq` (used by `scripts/kb-fields.sh` and `scripts/design-tokens.sh`), `git`, and the GitHub CLI `gh` (`gh auth login`, then check
  `gh auth status`). The app under test must run locally (or be reachable) and have a git checkout.
- A Jira Cloud site you can read and write, and access to Figma if you use `/qa-review-design`.

### 1. Clone this repository

```bash
git clone https://github.com/<owner>/ai-qa-agents.git ~/Projects/ai-qa-agents
cd ~/Projects/ai-qa-agents
```

Keep the folder named exactly `ai-qa-agents`. The commit guard fires only when the git top-level
folder of the target repo is named `ai-qa-agents`; the canon guard fires only for a path with an
`…/ai-qa-agents/.claude/rules/` segment. Under any other name they do nothing.

### 2. Environment variables: `~/.claude.env`

Secrets and machine paths live in one file in your home directory, outside any repository, so
every shell and every MCP server Claude Code starts can see them.

```bash
cp .env.example ~/.claude.env
echo 'source ~/.claude.env' >> ~/.zshrc      # or ~/.bashrc, then open a new shell
```

Edit the file. Every line must start with `export`.

| Variable | Meaning |
|---|---|
| `APP_SRC_PATH` | Absolute path of the app's source checkout (a git repo). Read by diff analysis, regression scoping, `/bug-fix` and design tokens. |
| `APP_USERNAME`, `APP_PASSWORD` | Login of a test account in the app. |
| `APP_API_TOKEN` | Optional. Token for the app's API, for seeding test data through `scripts/app-api.sh` (reads `APP_API_URL` from the profile). Sent as `Authorization: Bearer <token>`. |
| `APP_API_AUTH_HEADER` | Optional. Another header name for that token, e.g. `X-Api-Key:`. Default `Authorization: Bearer`. |
| `FIGMA_API_KEY` | Figma personal access token (read access), for `/qa-review-design`. |
| `JIRA_BASE_URL`, `JIRA_EMAIL`, `JIRA_API_TOKEN` | Jira REST access, used only to attach files (`scripts/jira-attach.sh`). The base URL looks like `https://your-site.example.com/`, with the trailing slash. The `atlassian` MCP server signs in through OAuth and does not read these. |
| `QA_AGENTS_KB_PATH` | Absolute path of the knowledge-base clone (step 7). |
| `KB_GIT_TOKEN` | Optional push token for the knowledge-base remote. |
| `KB_TEAM_MODE` | Optional. `1` = a fact needs two distinct authors to become `confirmed`. |

### 3. Profile: which app instance a session talks to

A profile holds the non-secret settings of one app instance (URLs, login form, design tokens).

```bash
cp profiles/default.env.example profiles/default.env
```

Edit `profiles/default.env`: at least `APP_BASE_URL`, and for `APP_LOGIN_MODE=form` the
`APP_LOGIN_URL` and the two field names of your login form. Profile files are plain
`KEY=VALUE` lines with no `export`, no quotes and no secrets. Details, extra profiles and what
loads them are in [`profiles/README.md`](profiles/README.md).

### 4. MCP servers

The workflows use these MCP servers, registered once for your user:

| Server | Purpose |
|---|---|
| `playwright` | Drives the browser: navigation, clicks, forms, screenshots. Runs `--isolated` and loads the cookie file written by `scripts/app-login.sh`. |
| `atlassian` | Reads Jira tickets, creates issues, posts comments (OAuth). |
| `filesystem` | Reads your app checkout for regression scoping. |
| `chrome-devtools` | Opt-in. Deep debugging: console, network, source-mapped stack traces (`/bug-report`). |
| `figma` | Opt-in. Design specs for `/qa-review-design`. |

```bash
bash scripts/activate.sh --help       # lists every option
bash scripts/activate.sh --mcp-lean   # playwright + atlassian + filesystem (daily functional QA)
bash scripts/activate.sh --all        # deploy all commands, then register the full MCP set
```

`--mcp-lean` needs `APP_SRC_PATH`; `--mcp` and `--all` also need `FIGMA_API_KEY`.
`--all` also links every file in `commands/` into `~/.claude/commands/`, which is what makes
`/qa-review` and the others available in any session. `bash scripts/activate.sh <name>`
deploys one command. Opt-in servers can be switched on or off later with
`scripts/enable-figma.sh`, `scripts/disable-figma.sh`, `scripts/enable-devtools.sh` and
`scripts/disable-devtools.sh`. Restart Claude Code after any change, then run `/mcp` to verify.

Then log in to the app once, so the browser starts with a valid session:

```bash
bash scripts/app-login.sh
```

It writes `.claude/.auth/app-storage.default.json` (gitignored). Because the browser runs
isolated, nothing survives a restart except that file: log in with the script, not by hand.

### 5. Jira configuration

```bash
cp config/jira.config.example.json config/jira.config.json
```

Fill in `site_url` (for example `https://your-site.example.com/`), the Jira project keys under
`projects`, and the ids of any custom fields you use. An empty id means "not configured": the
agent omits the field, or looks it up by name and tells you which id to paste here.

### 6. App description: `config/app.md`

```bash
cp config/app.md.example config/app.md
```

This is where the generic workflows learn about **your** app: main areas and URLs, how login
works, requests to block, known console noise, where server errors show up, how to seed test
data, what to run after a branch switch, code layout, UI quirks, things never to touch. Every
section is optional; keep it short and factual, and put no secrets in it. The agents read this
file instead of guessing.

### 7. Knowledge base

```bash
git clone https://github.com/<owner>/ai-qa-agents-kb.git ~/Projects/ai-qa-agents-kb
```

The folder must be named `ai-qa-agents-kb`. Set `QA_AGENTS_KB_PATH` to it in `~/.claude.env`
(step 2). Then follow the setup section of that repository's README: allow writes to the folder
in the sandbox settings, add the three permission entries for its scripts, set your git
identity, and run the check. Without a knowledge base the workflows still run (they report
`kb: absent`); they just do not learn between runs.

### 8. Permissions

`.claude/settings.json` ships with the hooks and a read-mostly allow list: the MCP servers,
`gh` read commands (`gh auth status`, `gh pr list`, `gh pr view`, `gh repo view`), read-only git
on `$APP_SRC_PATH`, and this repo's helper scripts. Machine-specific entries (your knowledge
base path, extra directories) go in `.claude/settings.local.json`, which is gitignored. Claude
Code merges the two. `printenv`, `env` and `export` are denied so secrets are not echoed into a
session. The `git -C "${APP_SRC_PATH}" ...` rules match that literal spelling, because Claude Code
matches the command text as the agent writes it and does not expand variables; the skills and
commands write those commands exactly so. Test data is seeded with the app's own seed command
(named in `config/app.md`) or with `bash scripts/app-api.sh`, never with bare `curl`.
Only `bash scripts/app-api.sh GET ...` and `POST ...` are pre-approved; PUT, PATCH and DELETE work but
Claude Code asks first. To skip the prompt, add e.g. `"Bash(bash scripts/app-api.sh PUT:*)"` (or
`PATCH`, `DELETE`) to the allow list. Only do that if agents may change or delete data without asking.

The hooks that ship with the repo: a profile loader (SessionStart), a git guard that blocks
commits without your say-so, a canon guard that blocks edits under `.claude/rules/`, an
optional stack guard ([`docs/parallel-dev-envs.md`](docs/parallel-dev-envs.md)) and loggers for
knowledge-base reads.

### 9. First run

```bash
claude        # started in this directory; the banner prints `Profile: default`
```

Then try `/create-test-cases PROJ-123` (no browser, no app writes) or `/qa-review PROJ-123`
(diff analysis included; `--no-diff` to skip) with a real ticket key. Output goes to `.claude/output/commands/<command>/<run>/` (gitignored).

### Optional settings

| Name | What it does |
|---|---|
| `APP_PROFILE` | Which profile is active; default `default`. Selects `profiles/<name>.env` and the cookie file `.claude/.auth/app-storage.<name>.json`. Set it in the `env` block of a settings file; how is explained in [`profiles/README.md`](profiles/README.md). |
| `APP_STORAGE_STATE` | Overrides the file `scripts/app-login.sh` writes the login session to (default `.claude/.auth/app-storage.<profile>.json`). |
| `AI_QA_AGENTS_PATH` | `mcp.json` contains `${AI_QA_AGENTS_PATH}` in the playwright cookie-file path. `scripts/activate.sh` does not edit that file: it reads this variable (default: the repo folder it runs from) and passes `$AI_QA_AGENTS_PATH/.claude/.auth/app-storage.default.json` to `claude mcp add playwright` when you run `--mcp`, `--mcp-lean` or `--all`. Set it only if the repo is not where you run the script from. |
| `QA_REVIEW_DIFF_DEFAULT` | Set in your profile (`profiles/<name>.env`). `on` (default, also when unset): `/qa-review` runs diff analysis and regression scope; `--no-diff` skips them for one run. `off`: the old opt-in behaviour, where only `--diff` runs them. Any other value is warned about and treated as `on`. |
| `config/figma-typography.tsv` | Optional, gitignored. Maps Figma text styles to font tokens for `/qa-review-design`: one line per style, `<Figma text style name><TAB><font token>`, for example `Body/M-14px` then a tab then `--font-size-m`. Read by `scripts/design-tokens.sh` (via dom-inspect). If the file is absent, the mapping is empty and typography is compared by raw values. |

## Adapting to your project

Edit in this order; the commands and skills themselves rarely need changes.

1. `config/app.md`: the single biggest lever. Describe your app's areas, login, quirks and
   seeding. Whatever the agents keep getting wrong belongs here.
2. `profiles/default.env`: URLs and login form. Add more profiles for staging or a second stack.
3. `config/jira.config.json`: your projects, issue types, custom field ids, labels.
4. `.claude/settings.json` and `.mcp.json`: allow list and MCP servers, if your toolchain differs.
5. The knowledge base: let it grow. Facts the agents record (`facts/codebase/`,
   `facts/workflow/`) are retrieved on later runs; recurring ones are proposed for promotion
   into `.claude/rules/` (the "canon"), which you curate by hand.
6. Last, the commands and skills: change a step only when the loop itself differs for you.

### Using GitLab instead of GitHub

The workflows use `gh` for pull requests. For GitLab, swap in `glab`:

| `gh` | `glab` |
|---|---|
| `gh auth status` | `glab auth status` |
| `gh pr list --search K --state all --json ...` | `glab mr list --search K --all --output json` |
| `gh pr view N --json ...` | `glab mr view N --output json --comments` |
| `gh pr create --base T --head B --title ... --body-file F --label L --draft` | `glab mr create --target-branch T --source-branch B --title ... --description "$(cat F)" --label L --draft` |

Keep the same `pr` key and `pull-request.json` file name in the workflow output. Verify every
flag against `glab --help` for your version, and add `glab` twins of the `gh` entries in the
`permissions.allow` list of `.claude/settings.json`.

## Repository layout

```
ai-qa-agents/
├── commands/                 workflows, one markdown file per slash command
├── .claude/
│   ├── skills/<name>/        one folder per skill, loaded by Claude Code
│   ├── rules/                canon: rules loaded into every run (curated by you only)
│   ├── settings.json         shared permissions and hooks
│   └── output/               gitignored: screenshots, reports, run output
├── config/                   *.example templates; real jira.config.json and app.md are gitignored
├── profiles/                 per-instance settings (see profiles/README.md)
├── scripts/                  activate, login, MCP toggles, Jira upload, hooks
├── docs/parallel-dev-envs.md two isolated app stacks, one for you and one for the agents
├── .env.example              template for ~/.claude.env
├── mcp.json                  source of truth for the MCP server set
└── .mcp.json                 project-scope playwright + filesystem, parameterised by the profile
```

## Versioning commands and skills

Each command and skill carries `version` and `changed` in its frontmatter. `changed:` must be
today's date on any commit that touches one; the pre-commit hook that `scripts/activate.sh`
installs (`scripts/check-changed.sh`) refuses the commit otherwise. Fix it with
`bash scripts/stamp-changed.sh <file>...` and stage again.

## Conventions the agents follow

See [`CLAUDE.md`](CLAUDE.md): no silent deletes, no commits without asking (the knowledge base
is the one carve-out, published only through its `bin/publish.sh`), profiles through
environment variables rather than hard-coded hosts, the knowledge-base retrieval protocol for
every skill, and the rule that `.claude/rules/` is never edited by an agent.

## License

MIT, see [`LICENSE`](LICENSE).
