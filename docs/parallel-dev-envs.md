# Parallel dev stacks for the agents

Run two complete stacks of your app on one machine: yours, and a second, isolated one that the
agents use. Neither can see the other.

## Why

- An agent run never collides with your own dev work: no half-finished migration, no branch
  switch under your feet, no test record appearing in the list you are looking at.
- Separate data. Agents create, edit and delete records freely. Your database stays yours, and
  the agents' database can be reset to a fresh state at any time.
- Separate ports. Both stacks run at once, each reachable on its own URL, so you can reproduce
  a bug on one while the other keeps serving a test run.
- Separate source checkout. The agents' stack builds from its own clone of the app, so the
  branch an agent tests or fixes is independent of the one you have checked out.

The setup below assumes a Docker Compose based app. The names are examples: `myapp` is your
stack, `myapp-agent` is the agents' stack. Use any names, as long as you use them consistently.

## 1. Stack side

**Pick a second set of ports.** Shift every host port you publish by a fixed offset and check
that they are free (`lsof -nP -iTCP:<port> -sTCP:LISTEN` prints nothing).

| Service | yours | agents' stack |
|---|---|---|
| web (the app UI) | 3000 | 3100 |
| database | 5432 | 5433 |
| cache | 6379 | 6380 |

**Give the second project its own name.** Compose derives container, volume and network names
from the project name, so a different project name is what keeps the stacks apart. Set it with
`COMPOSE_PROJECT_NAME` (or a `name:` line in the compose file), and select the files explicitly
so the other stack's `.env` and override files are never loaded:

```bash
# env.sh in the agents' stack directory: `source env.sh` before ad-hoc `docker compose` commands
export COMPOSE_PROJECT_NAME=myapp-agent
export COMPOSE_FILE=/path/to/myapp/docker-compose.yml:/path/to/myapp-agent/compose.agent.yml
export COMPOSE_ENV_FILES=/path/to/myapp-agent/.env
```

**Add an overlay that changes only ports and the network name.** `!override` replaces the base
port list instead of appending to it (needs Compose 2.24 or newer):

```yaml
# compose.agent.yml
services:
  web:
    ports: !override
      - "127.0.0.1:3100:3000"
  db:
    ports: !override
      - "127.0.0.1:5433:5432"
  cache:
    ports: !override
      - "127.0.0.1:6380:6379"
networks:
  default:
    name: myapp-agent_default
```

Give the network an explicit name. Without it, two projects that share a hard-coded network
name join the same one, and a service name such as `db` resolves to a container of either stack.

**Give it its own state.** A separate `.env` (mode 600) with new secrets and tokens, a separate
database volume, and a separate clone of the app source. Point the stack's URL setting (the
host the app believes it is served from) at `127.0.0.1:3100`: using `127.0.0.1` for one stack
and `localhost` for the other also gives each its own browser cookie jar, so two logins never
collide.

Check: `docker network inspect myapp_default` lists no `myapp-agent-*` container, and the UI
answers on `http://127.0.0.1:3100`.

Do not use project-wide shortcuts (a `make reset` or a setup script) that assume the first
stack's names and paths. Plain `up`, `down` and `exec` from the agents' directory are fine.

## 2. Claude Code side (this repo)

All of this is gitignored and per machine. See `profiles/README.md` for how profiles load.

1. `profiles/agent.env`: copy `profiles/default.env.example` and point it at the second stack:
   `APP_BASE_URL=http://127.0.0.1:3100`, the matching `APP_LOGIN_URL`, `APP_API_URL`,
   `APP_SRC_PATH` (the agents' clone), `APP_STACK_PATH` (the agents' stack directory),
   `COMPOSE_PROJECT_NAME=myapp-agent`.
2. Credentials for that instance: `~/.claude.env.agent` (mode 600) with `APP_USERNAME`,
   `APP_PASSWORD` and, if you seed data, `APP_API_TOKEN`. Every line starts with `export`.
   Your `~/.claude.env` stays as it is.
3. Make it this repo's default: in `.claude/settings.local.json` set
   `"env": { "APP_PROFILE": "agent" }`, and add the agents' checkout to
   `permissions.additionalDirectories`. Also allow writes to the agents' stack directory in the
   sandbox settings of `~/.claude/settings.json`
   (`sandbox.filesystem.allowWrite`) if you use the sandbox.
4. Start `claude` here. The banner must say `Profile: agent`. Run `bash scripts/app-login.sh`
   once; it writes `.claude/.auth/app-storage.agent.json`, the cookie file the browser loads.
5. For one session on your own stack, set `APP_PROFILE=default` through a settings file, for
   example `profiles/default.settings.json` containing `{"env":{"APP_PROFILE":"default"}}`
   and `claude --settings profiles/default.settings.json`.

## 3. Turn on the stack guard

The sandbox lets a session reach the Docker socket and loopback, so a plain
`docker exec myapp-db-1 ...` or `psql -h127.0.0.1 -p5432` would reach your own stack. The
`stack-guard` hook (`scripts/knowledge/stack-guard.py`, a `PreToolUse` hook on Bash, already
wired in `.claude/settings.json`) refuses such commands. It does nothing until
`STACK_GUARD_PROTECT` is set.

The guard protects the stack the active profile does **not** own. So the profile of the
agents' stack names *your* stack, and the profile of your stack names the agents':

```
# profiles/agent.env (or profiles/agent.local.env): protect your own stack from the agents
STACK_GUARD_PROTECT=myapp-
STACK_GUARD_PORTS=3000,5432,6379
STACK_GUARD_SERVICES=web,db,cache

# profiles/default.local.env: the mirror image
STACK_GUARD_PROTECT=myapp-agent-
STACK_GUARD_PORTS=3100,5433,6380
STACK_GUARD_SERVICES=web,db,cache
```

| Variable | Meaning |
|---|---|
| `STACK_GUARD_PROTECT` | Container prefix of the protected stack, with the trailing dash (`myapp-` matches `myapp-db-1`). Unset or empty switches the guard off. |
| `STACK_GUARD_SERVICES` | Optional, comma separated. Only these service names count as protected containers. Unset: any name after the prefix. |
| `STACK_GUARD_PORTS` | Optional, comma separated loopback ports of the protected stack. |
| `STACK_GUARD_NETWORKS` | Optional, comma separated extra network names of the protected stack. |
| `COMPOSE_PROJECT_NAME` / `APP_STACK_PATH` | Name the session's own project (the basename of the path is used when the name is unset). The guard uses it to allow `docker volume rm` / `docker network rm` of its own `<project>_...` resources. |

A Bash command is blocked (exit 2, with a one-line reason) when it:

1. names a container of the protected stack;
2. selects the protected compose project explicitly (`-p myapp`, `--project-name`, an inline
   `COMPOSE_PROJECT_NAME=`);
3. clears the compose selection (`unset COMPOSE_...`, an empty `COMPOSE_PROJECT_NAME=`,
   `env -i`), so discovery would fall back to whichever directory the command runs in;
4. uses a loopback port of the protected stack (`localhost:3000`, `127.0.0.1:5432`,
   `mysql -P`, `redis-cli -p`; a bare `localhost/...` URL counts when port 80 is listed);
5. runs a bulk Docker command that hits every stack (`docker system|volume|network|container
   prune`, `xargs docker rm`, `docker rm $(...)`, `docker volume rm <name>` of a name outside
   the own project);
6. joins the protected stack's network (`--network`, `docker network connect`).

Read-only tools (`grep`, `echo`, `cat`, `git`, `ls` and the like) are skipped, because a
container name inside a grep pattern reaches nothing; command substitutions inside them are
still scanned. Values come from the environment, else from `profiles/<profile>.env` overridden
by `profiles/<profile>.local.env`. On any parse error the guard allows the command.

It is a name-and-port guard, not a sandbox: a container addressed by id, a raw socket
(`nc`, a script) or anything that resolves the other stack indirectly gets through.

**Check isolation from inside a session** on the agents' profile: `docker exec myapp-db-1 true`
must be refused by the guard, while `docker compose ps` (with the agents' selection) lists only
`myapp-agent-*` containers.

## 4. Routine tasks

| Task | How |
|---|---|
| start / stop | `docker compose up -d` / `docker compose down` from the agents' directory, after `source env.sh` |
| reset to fresh data | `docker compose down -v`, then `up -d`, then your app's migration and seed steps |
| after switching the agents' branch | reinstall dependencies and rebuild in the agents' clone |
| teardown | `docker compose down -v --remove-orphans`, then remove the agents' directory and profile |
