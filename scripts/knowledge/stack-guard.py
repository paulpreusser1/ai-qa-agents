#!/usr/bin/env python3
"""
PreToolUse(Bash) hook: keeps a session on its own Docker stack.

Optional. A machine can run two complete stacks of the app side by side: your
own (compose project `myapp`, containers `myapp-<service>-1`) and an isolated
one for the agents (project `myapp-agent`). The active profile
(profiles/<profile>.env, see scripts/profile-load.sh) names the stack the
session must NOT touch: STACK_GUARD_PROTECT is its container prefix, and
STACK_GUARD_SERVICES, STACK_GUARD_PORTS and STACK_GUARD_NETWORKS narrow the
match. A command that would reach that stack is blocked before it runs. The
sandbox allows the Docker socket and loopback, so without this a plain
`docker exec myapp-db-1 ...` or `psql -h127.0.0.1 -p5432` would go through.

Off by default: with STACK_GUARD_PROTECT unset or empty the hook does nothing.

Reads the hook payload on stdin. Exit 2 blocks the tool call and hands the
one-line reason on stderr back to the agent. Any other outcome exits 0.

Granularity: the command is split into shell segments (`;`, `&&`, `||`, `|`, `&`,
newline) and each segment is judged on its own. A segment whose first word (after
any leading VAR=value assignments) is a read-only tool (grep, echo, cat, sed, awk,
git, ls and the like) is skipped, because a container name inside a grep pattern
or a URL inside an echo reaches nothing. Command substitutions inside such a
segment (`$(...)`, backticks) are still scanned: `echo $(curl ...)` connects.

Rules (any match blocks)
------------------------
  1. container  a container name of the protected project:
                <PROTECT>(<service>|...)(-<n>)?, where the services come from
                STACK_GUARD_SERVICES (comma separated) or, when that is unset,
                any name. The `-1` suffix is optional, so a
                `name=<PROTECT>db` filter matches too.
  2. project    the protected project selected explicitly: `-p <name>`, `-p<name>`,
                `--project-name <name>`, `--project-name=<name>` or an inline
                `COMPOSE_PROJECT_NAME=<name>`, where <name> is PROTECT without its
                trailing dash. `myapp-agent` does not match `myapp` and vice versa.
  3. unselect   clearing the compose selection so discovery would fall back to
                whatever directory the command runs in: `unset COMPOSE_...`,
                an empty `COMPOSE_PROJECT_NAME=` / `COMPOSE_FILE=` / `COMPOSE_ENV_FILES=`,
                `env -i` / `env --ignore-environment`, `env -u COMPOSE_...`.
  4. port       a loopback port of the protected stack (STACK_GUARD_PORTS):
                `localhost:<port>`, `127.0.0.1:<port>`, `0.0.0.0:<port>`,
                `[::1]:<port>`, `host.docker.internal:<port>`; `mysql ... -P <port>`;
                `redis-cli ... -p <port>`; and, when 80 is listed, a bare
                `localhost/...` or `127.0.0.1/...` URL (port 80 is implicit there).
  5. bulk       Docker commands that do not name a stack and so hit both:
                `docker system|volume|network|container prune`, `xargs docker
                stop|kill|rm|restart|pause`, `docker stop|kill|rm|... $(...)`, and
                `docker volume|network rm <name>` unless every name starts with the
                own project's `<project>_` prefix (with no own project known, only
                a bare `rm` with no names is blocked).
  6. network    joining the protected stack's Docker network: `--network`/`--net`
                naming `<project>_<anything>` or one of STACK_GUARD_NETWORKS, and
                `docker network connect` to the same.

Where the values come from: the environment when present, else the profile
files, mirroring scripts/profile-load.sh: profile = APP_PROFILE (default
`default`), each key read from profiles/<profile>.env and overridden by
profiles/<profile>.local.env. The own project is COMPOSE_PROJECT_NAME, else the
basename of APP_STACK_PATH, else unknown. Fail open on any parse error.

Not covered, by design (a name-and-port guard, not a sandbox): a container
addressed by id, a raw socket to a port (`nc`, python), or anything that
resolves the other stack indirectly.
"""

import json
import os
import re
import sys

HOSTS = r"(?:localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\]|host\.docker\.internal)"
SEGMENT = r"[^;&|\n]*"
SPLIT_RE = re.compile(r"[;&|\n]+")
ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=\S*$")
SUBST_RE = re.compile(r"\$\(|`")
READ_ONLY = frozenset((
    "grep", "rg", "egrep", "fgrep", "echo", "printf", "cat", "sed", "awk", "git",
    "ls", "head", "tail", "wc", "diff", "stat", "file", "which", "sort", "uniq",
    "cut", "tr", "jq", "less", "type", "basename", "dirname", "realpath", "pwd",
    "date", "test", "[", "true",
))


def rules(protect: str, ports, services, networks):
    project = protect.rstrip("-")
    names = "|".join(re.escape(x) for x in services) if services else r"[a-z0-9_-]+"
    container = r"\b%s(?:%s)(?:-\d+)?\b" % (re.escape(protect), names)
    # (?![\w.-]) stops `myapp` from matching the start of `myapp-agent` or `myapp.txt`.
    name = r"['\"]?%s['\"]?(?![\w.-])" % re.escape(project)
    nets = r"(?:%s)" % "|".join(
        [r"%s_[\w-]+" % re.escape(project)] + [re.escape(n) for n in networks])
    nets = r"['\"]?%s['\"]?(?![\w.-])" % nets
    out = [
        ("container", re.compile(container)),
        # -p / --project-name only mean "project" on a docker compose command line.
        ("project", re.compile(
            r"\bdocker(?:\s+compose|-compose)\b%s?(?:\s-p\s*|\s--project-name(?:\s+|=))%s"
            % (SEGMENT, name))),
        ("project", re.compile(r"\bCOMPOSE_PROJECT_NAME=%s" % name)),
        ("unselect", re.compile(r"\bunset\b%s\bCOMPOSE_" % SEGMENT)),
        ("unselect", re.compile(
            r"\bCOMPOSE_(?:PROJECT_NAME|FILE|ENV_FILES)=(?:\"\"|'')?(?=\s|$)")),
        ("unselect", re.compile(r"\benv\s+(?:-\w+\s+)*(?:-i|--ignore-environment)\b")),
        ("unselect", re.compile(r"\benv\b%s(?:-u|--unset)[\s=]+COMPOSE_" % SEGMENT)),
        ("bulk", re.compile(r"\bdocker\s+(?:system|volume|network|container)\s+prune\b")),
        ("bulk", re.compile(
            r"\bxargs\b%s\bdocker\s+(?:container\s+)?(?:stop|kill|rm|restart|pause)\b" % SEGMENT)),
        ("bulk", re.compile(
            r"\bdocker\s+(?:container\s+)?(?:stop|kill|rm|restart|pause)\b%s\$\(" % SEGMENT)),
        ("network", re.compile(r"(?:--network|--net)[\s=]+%s" % nets)),
        ("network", re.compile(r"\bdocker\s+network\s+connect\s+(?:-\S+\s+)*%s" % nets)),
    ]
    if ports:
        port = r"(?:%s)(?!\d)" % "|".join(re.escape(p) for p in ports)
        out.append(("port", re.compile(r"(?<![\w.-])%s:%s" % (HOSTS, port))))
        out.append(("port", re.compile(
            r"\bmysql(?:dump|admin|sh)?\b%s(?:\s-P\s?|\s--port[\s=])%s" % (SEGMENT, port))))
        out.append(("port", re.compile(r"\bredis-cli\b%s\s-p\s?%s" % (SEGMENT, port))))
        if "80" in ports:
            out.append(("port", re.compile(r"(?<![\w.-])(?:localhost|127\.0\.0\.1)(?::80)?/")))
    return out


RM_RE = re.compile(r"\bdocker\s+(?:volume|network)\s+(?:rm|remove)\b(%s)" % SEGMENT)


def rm_offence(command: str, own_project: str):
    """`docker volume|network rm` naming anything outside the own project, or nothing."""
    if not own_project:
        # Own project unknown: only a bare `rm` (no names, so no selection) is blocked.
        for m in RM_RE.finditer(command):
            if not [t for t in m.group(1).split() if not t.startswith("-")]:
                return m.group(0).strip()
        return None
    prefix = own_project + "_"
    for m in RM_RE.finditer(command):
        names = [t.strip("'\"") for t in m.group(1).split() if not t.startswith("-")]
        if not names or any(not n.startswith(prefix) for n in names):
            return m.group(0).strip()
    return None


def scannable(segment: str) -> str:
    """The part of a shell segment that can reach anything.

    A segment led by a read-only tool is reduced to its command substitutions
    (from the first `$(` or backtick to the end), or to nothing.
    """
    words = segment.split()
    while words and ASSIGN_RE.match(words[0]):
        words.pop(0)
    if not words or words[0] not in READ_ONLY:
        return segment
    m = SUBST_RE.search(segment)
    return segment[m.start():] if m else ""


def offence(command: str, protect: str, ports, own: str, services=(), networks=()):
    compiled = rules(protect, ports, services, networks)
    for segment in SPLIT_RE.split(command):
        text = scannable(segment)
        if not text.strip():
            continue
        text = " " + text
        for label, rx in compiled:
            m = rx.search(text)
            if m:
                return label, m.group(0).strip()
        matched = rm_offence(text, own)
        if matched:
            return "bulk", matched
    return None


def read_key(path: str, key: str):
    try:
        with open(path) as fh:
            for line in fh:
                if line.startswith(key + "="):
                    return line.split("=", 1)[1].strip().strip("'\"")
    except OSError:
        pass
    return None


def profile_value(key: str, profile_dir: str, profile: str) -> str:
    value = os.environ.get(key, "").strip()
    if value:
        return value
    value = read_key(os.path.join(profile_dir, profile + ".env"), key) or ""
    overlay = read_key(os.path.join(profile_dir, profile + ".local.env"), key)
    if overlay is not None:
        value = overlay
    return value.strip()


def csv(value: str):
    return [p.strip() for p in value.split(",") if p.strip()]


def settings():
    """(protect prefix, ports, own project, services, networks) for the active profile."""
    profile_dir = os.path.join(os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd(), "profiles")
    profile = os.environ.get("APP_PROFILE", "").strip() or "default"

    def get(key):
        return profile_value(key, profile_dir, profile)

    protect = get("STACK_GUARD_PROTECT")
    ports = [p for p in csv(get("STACK_GUARD_PORTS")) if p.isdigit()]
    own = get("COMPOSE_PROJECT_NAME")
    if not own:
        stack = get("APP_STACK_PATH")
        own = os.path.basename(stack.rstrip("/")) if stack else ""
    return protect, ports, own, csv(get("STACK_GUARD_SERVICES")), csv(get("STACK_GUARD_NETWORKS"))


def main() -> int:
    protect, ports, own, services, networks = settings()
    if not protect:
        return 0
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return 0
    if payload.get("tool_name") != "Bash":
        return 0
    command = (payload.get("tool_input") or {}).get("command") or ""
    if not isinstance(command, str) or not command:
        return 0

    hit = offence(command, protect, ports, own, services, networks)
    if hit is None:
        return 0

    profile = os.environ.get("APP_PROFILE", "").strip() or "default"
    label, matched = hit
    sys.stderr.write(
        "stack-guard: blocked (%s rule matched %r). Profile %s owns the %s stack only; "
        "containers, project, network and ports of %s belong to the other instance, and "
        "bulk Docker commands hit both. Keep the active profile's compose selection as it is.\n"
        % (label, matched, profile, own or "its own", protect.rstrip("-"))
    )
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        sys.exit(0)
