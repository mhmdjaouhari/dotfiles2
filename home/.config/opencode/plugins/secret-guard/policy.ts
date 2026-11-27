// Pure policy logic for the secret-guard plugin. No OpenCode imports so it can be
// unit-tested with `bun test` and reasoned about on its own.
//
// Threat model: stop the agent from (a) reading files that typically hold
// secrets, (b) publishing work (git push / PR mutations), and (c) editing its
// own guard rails. Pattern matching cannot stop a determined adversary
// (e.g. `python -c "open('.e'+'nv')"`), so tool output is also redacted as a
// last line of defence. OS-level sandboxing is the only hard boundary.

import os from "node:os"
import path from "node:path"

const HOME = os.homedir()

// Template/example env files are safe and useful for the agent to read.
const SAFE_ENV_SUFFIX = /^\.env\.(example|sample|template|dist|defaults|schema)$/i

// Basenames that typically hold secrets.
const SECRET_BASENAME: RegExp[] = [
  /^\.env$/i,
  /^\.env\..+/i, // .env.local, .env.production, ... (minus SAFE_ENV_SUFFIX)
  /^.+\.env$/i, // prod.env, secrets.env
  /^\.envrc$/i,
  /^\.(netrc|_netrc|pgpass|npmrc|pypirc|git-credentials|htpasswd|my\.cnf|s3cfg|boto)$/i,
  /\.(pem|key|p12|pfx|jks|keystore|gpg|kdbx|ovpn|tfvars|tfstate|tfstate\.backup)$/i,
  /^id_(rsa|dsa|ecdsa|ed25519)(_sk)?$/i, // private keys (the .pub variants stay readable)
  // Data files only, so source modules like secrets.ts stay readable.
  /^(credentials|secrets?)(\.[\w-]+)?\.(json|ya?ml|toml|ini|txt|env|xml|conf|cfg|properties)$/i,
  /service[-_]?account.*\.json$/i,
  /^auth\.json$/i, // opencode + many CLIs keep tokens here
  /^\.credentials\.json$/i,
]

// Directories whose entire content is secret material (resolved absolute prefixes).
const SECRET_DIRS = [
  ".ssh",
  ".gnupg",
  ".aws",
  ".azure",
  ".kube",
  ".docker",
  ".config/gh",
  ".config/gcloud",
  ".config/hub",
  ".local/share/opencode", // auth.json, session DB
  ".password-store",
].map((d) => path.join(HOME, d) + path.sep)

// The guard's own config: the agent may read it but never modify it.
const PROTECTED_WRITE_PATHS = [
  path.join(HOME, ".config/opencode") + path.sep,
  path.join(HOME, ".opencode") + path.sep,
  "/etc/opencode/",
]

export function isSecretPath(p: string, cwd = process.cwd()): boolean {
  if (!p) return false
  let raw = p.trim().replace(/^file:\/\//, "").replace(/^["']|["']$/g, "")
  if (raw.startsWith("~")) raw = path.join(HOME, raw.slice(1))
  const abs = path.resolve(cwd, raw)
  if (abs.startsWith("/proc/") && /\/environ$/.test(abs)) return true
  if (SECRET_DIRS.some((d) => abs.startsWith(d) || abs + path.sep === d)) return true
  const base = path.basename(abs)
  if (SAFE_ENV_SUFFIX.test(base)) return false
  return SECRET_BASENAME.some((re) => re.test(base))
}

export function isProtectedWritePath(p: string, cwd = process.cwd()): boolean {
  if (!p) return false
  let raw = p.trim()
  if (raw.startsWith("~")) raw = path.join(HOME, raw.slice(1))
  const abs = path.resolve(cwd, raw) + (raw.endsWith("/") ? path.sep : "")
  return PROTECTED_WRITE_PATHS.some((d) => abs.startsWith(d) || abs + path.sep === d)
}

// Sample secret names a glob in a shell command is tested against, so that
// `cat .en*` or `cat ~/.ssh/id_*` are caught even though no literal matches.
const GLOB_PROBES = [".env", ".env.local", ".env.production", ".envrc", "id_rsa", "id_ed25519", "server.pem", "tls.key", "credentials.json", ".netrc", ".npmrc"]

function globToRegExp(glob: string): RegExp {
  let re = ""
  for (const ch of glob) {
    if (ch === "*") re += "[^/]*"
    else if (ch === "?") re += "[^/]"
    else if ("[]".includes(ch)) re += ch
    else re += ch.replace(/[.+^${}()|\\]/g, "\\$&")
  }
  return new RegExp(`^${re}$`)
}

// Split a shell command into candidate path-ish tokens: whitespace, quotes,
// redirections, `=` (for --file=.env) and shell punctuation are separators.
function shellTokens(cmd: string): string[] {
  return cmd.split(/[\s"'`=<>|;&(){}]+/).filter(Boolean)
}

export function shellReadsSecret(cmd: string, cwd = process.cwd()): string | undefined {
  for (const tok of shellTokens(cmd)) {
    if (tok.startsWith("-") && !tok.includes("/")) continue
    if (isSecretPath(tok, cwd)) return tok
    if (/[*?[]/.test(tok)) {
      const dir = path.dirname(tok)
      const re = globToRegExp(path.basename(tok))
      for (const probe of GLOB_PROBES) {
        if (re.test(probe) && isSecretPath(path.join(dir, probe), cwd)) return tok
      }
    }
  }
  // `env`, `printenv`, `set`, `export -p` dump the environment. The env is
  // scrubbed too, but blocking is clearer feedback for the model.
  if (/(^|[;&|(]|&&|\|\|)\s*(env|printenv|export\s+-p|declare\s+-x)\s*($|[;&|)])/.test(cmd)) return "environment dump"
  return undefined
}

// Mirrors ~/.claude/hooks/block-remote-git.sh. The boundary `(^|[;&|(\s"'`])`
// also catches commands wrapped in `bash -c "..."`, `sh -c '...'`, `xargs`, `eval`.
const B = String.raw`(?:^|[;&|(\s"'\x60])`
const GIT_GLOBAL_OPTS = String.raw`(?:(?:-[cC]|--(?:git-dir|work-tree|namespace|exec-path|super-prefix|config-env))[\s=]\S+\s+|--?[\w-]+\s+)*`

const PUBLISH_RULES: Array<[RegExp, string]> = [
  [new RegExp(`${B}git\\s+${GIT_GLOBAL_OPTS}push(?=$|[\\s"'\\x60;&|)])`), "'git push' is not permitted. Commit locally; the user pushes manually."],
  [new RegExp(`${B}git\\s+${GIT_GLOBAL_OPTS}(send-email|request-pull)\\b`), "publishing commits via git is not permitted."],
  [new RegExp(`${B}gh\\s+pr\\s+(create|merge|ready|close|reopen|edit|comment|review|update-branch|lock|unlock)\\b`), "creating or modifying pull requests via 'gh pr' is not permitted. The user handles PRs manually."],
  [new RegExp(`${B}gh\\s+api\\b[^;&|]*/pulls\\b`), "touching pull requests via 'gh api .../pulls' is not permitted."],
  [new RegExp(`${B}gh\\s+api\\b[^;&|]*(-X\\s*|--method[\\s=]+)(POST|PUT|PATCH|DELETE)\\b`, "i"), "mutating GitHub API calls via 'gh api' are not permitted."],
  [new RegExp(`${B}gh\\s+api\\s+graphql\\b[^;&|]*\\bmutation\\b`, "i"), "GraphQL mutations via 'gh api' are not permitted."],
  [new RegExp(`${B}gh\\s+(repo\\s+(create|delete|edit|fork|rename|archive|sync)|release\\s+(create|delete|edit|upload)|secret\\s+set|workflow\\s+run)\\b`), "publishing via 'gh' is not permitted."],
  [new RegExp(`${B}hub\\s+(push|pull-request)\\b`), "publishing via 'hub' is not permitted."],
  [new RegExp(`${B}glab\\s+mr\\s+(create|merge|update|approve|close|reopen)\\b`), "merge-request mutations via 'glab' are not permitted."],
  [new RegExp(`${B}sudo\\b`), "'sudo' is not permitted."],
]

export function shellPublishViolation(cmd: string): string | undefined {
  for (const [re, reason] of PUBLISH_RULES) if (re.test(cmd)) return reason
  return undefined
}

// Last-line-of-defence redaction of secret-looking values in tool output.
const REDACTIONS: Array<[RegExp, string]> = [
  [/-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----/g, "[REDACTED PRIVATE KEY]"],
  [/\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})\b/g, "[REDACTED GITHUB TOKEN]"],
  [/\bsk-(?:ant-|proj-|live-|test-)?[A-Za-z0-9_-]{20,}\b/g, "[REDACTED API KEY]"],
  [/\b(AKIA|ASIA)[A-Z0-9]{16}\b/g, "[REDACTED AWS KEY]"],
  [/\bxox[abposr]-[A-Za-z0-9-]{10,}\b/g, "[REDACTED SLACK TOKEN]"],
  [/\bAIza[0-9A-Za-z_-]{35}\b/g, "[REDACTED GOOGLE KEY]"],
  [/\bnpm_[A-Za-z0-9]{36}\b/g, "[REDACTED NPM TOKEN]"],
  // Env-style UPPER_SNAKE assignments with a literal value (case-sensitive on
  // purpose: redacting `token = getToken()` in source would make the agent
  // write "[REDACTED]" back into code). `${...}`/`$VAR` references are kept.
  [/(\b[A-Z0-9_]*(?:SECRET|TOKEN|PASSWORD|PASSWD|API_?KEY|PRIVATE_?KEY|ACCESS_?KEY|CREDENTIALS?|AUTHORIZATION|DSN|DATABASE_URL)[A-Z0-9_]*["']?\s*[:=]\s*["']?)(?!\$)([^\s"',;]{8,})/g, "$1[REDACTED]"],
  // Credentials embedded in URLs: scheme://user:pass@host
  [/\b([a-z][a-z0-9+.-]*:\/\/[^\s:/@]+:)([^\s@/]+)@/gi, "$1[REDACTED]@"],
]

export function redact(text: string): string {
  let out = text
  for (const [re, repl] of REDACTIONS) out = out.replace(re, repl)
  return out
}

// Env var names stripped from every shell the agent spawns.
export const SECRET_ENV_NAME = /(SECRET|TOKEN|PASSWORD|PASSWD|API_?KEY|PRIVATE_?KEY|ACCESS_?KEY|CREDENTIAL|_AUTH$|^AUTH_|DSN$|DATABASE_URL|OPENCODE_SERVER_PASSWORD)/i

// Recursively collect string leaves of a tool input so path checks do not
// depend on each tool's field names (filePath, path, paths[], pattern...).
export function stringLeaves(v: unknown, out: string[] = [], depth = 0): string[] {
  if (depth > 6) return out
  if (typeof v === "string") out.push(v)
  else if (Array.isArray(v)) for (const x of v) stringLeaves(x, out, depth + 1)
  else if (v && typeof v === "object") for (const x of Object.values(v)) stringLeaves(x, out, depth + 1)
  return out
}
