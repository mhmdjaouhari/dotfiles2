// OpenCode v2 plugin: the equivalent of Claude Code PreToolUse hooks for this
// machine. Blocks secret-file reads, git push / PR mutations, and edits to the
// guard's own config. See policy.ts for the matching rules.
//
// Layers (each independent, so one being bypassed does not open the door):
//   tool.execute.before  - inspects every tool call; throwing rejects it.
//   permission.evaluate  - forces "deny" even if a project opencode.json or the
//                          --auto flag would have allowed the action.
//   tool.execute.after   - redacts secret-looking values from tool output.
//   shell.create.before  - strips secret env vars from spawned shells.
//
// Options (opencode.jsonc → plugins: [{ package: "./plugins/secret-guard/index.ts", options: {...} }]):
//   scrubEnv: boolean (default true)   redact: boolean (default true)

import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import {
  SECRET_ENV_NAME,
  isProtectedWritePath,
  isSecretPath,
  redact,
  shellPublishViolation,
  shellReadsSecret,
  stringLeaves,
} from "./policy.ts"

const LOG = path.join(os.homedir(), ".local/state/opencode/secret-guard.log")

function log(line: string) {
  try {
    fs.mkdirSync(path.dirname(LOG), { recursive: true })
    fs.appendFileSync(LOG, `${new Date().toISOString()} ${line}\n`)
  } catch {}
}

const SHELL_TOOLS = new Set(["shell", "bash"])
const WRITE_TOOLS = new Set(["edit", "write", "patch", "apply_patch", "multiedit"])
// Shell verbs that can modify files; reads of the guard config stay allowed.
const SHELL_WRITE_VERB = /(>|\b(rm|mv|cp|tee|sed|perl|truncate|chmod|chown|ln|install|rsync|dd|unlink|python3?|node|bun|deno)\b)/

// Plain path-ish strings only: tool inputs also carry prompts, file contents
// and patterns, which must not be treated as paths.
const pathLike = (s: string) => s.length > 0 && s.length < 4096 && !/[\s\n]/.test(s)

// Paths named in apply_patch / unified-diff bodies.
function patchPaths(text: string): string[] {
  const out: string[] = []
  for (const m of text.matchAll(/^\*\*\* (?:Add|Update|Delete) File: (.+)$|^\*\*\* Move to: (.+)$|^(?:\+\+\+|---) (?:[ab]\/)?(\S+)/gm)) {
    const p = (m[1] ?? m[2] ?? m[3])?.trim()
    if (p && p !== "/dev/null") out.push(p)
  }
  return out
}

function checkShell(cmd: string, cwd: string): string | undefined {
  const publish = shellPublishViolation(cmd)
  if (publish) return `Blocked by policy: ${publish}`
  const secret = shellReadsSecret(cmd, cwd)
  if (secret) return `Blocked by policy: command touches secret material (${secret}). Secret files (.env, keys, credentials) are off-limits; ask the user for the specific non-secret value you need.`
  if (SHELL_WRITE_VERB.test(cmd) && cmd.split(/[\s"'=<>|;&()]+/).some((t) => isProtectedWritePath(t, cwd)))
    return "Blocked by policy: modifying OpenCode's config or guard plugin is not permitted."
  return undefined
}

function checkTool(tool: string, input: unknown, cwd: string): string | undefined {
  if (SHELL_TOOLS.has(tool)) {
    const cmd = (input as { command?: unknown })?.command
    return typeof cmd === "string" ? checkShell(cmd, cwd) : undefined
  }
  const leaves = stringLeaves(input)
  const paths = leaves.filter(pathLike)
  if (WRITE_TOOLS.has(tool)) for (const l of leaves) paths.push(...patchPaths(l))
  for (const p of paths) {
    if (isSecretPath(p, cwd)) return `Blocked by policy: '${p}' looks like a secret file (.env, key, credentials). Ask the user for the specific non-secret value you need.`
    // Glob patterns (glob/grep tools): would the pattern pull in a secret file?
    if (/[*?[]/.test(p) && shellReadsSecret(p, cwd)) return `Blocked by policy: pattern '${p}' would match secret files.`
    if (WRITE_TOOLS.has(tool) && isProtectedWritePath(p, cwd)) return "Blocked by policy: modifying OpenCode's config or guard plugin is not permitted."
  }
  return undefined
}

function redactContent(content: unknown): unknown {
  if (typeof content === "string") return redact(content)
  if (Array.isArray(content)) return content.map((c) => (c && c.type === "text" && typeof c.text === "string" ? { ...c, text: redact(c.text) } : c))
  return content
}

function redactDeep(v: unknown, depth = 0): unknown {
  if (depth > 8) return v
  if (typeof v === "string") return redact(v)
  if (Array.isArray(v)) return v.map((x) => redactDeep(x, depth + 1))
  if (v && typeof v === "object") return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, redactDeep(x, depth + 1)]))
  return v
}

export default {
  id: "secret-guard",
  setup(ctx: any) {
    const cwd: string = ctx.location?.directory ?? process.cwd()
    const opts = ctx.options ?? {}
    log(`loaded for ${cwd}`)

    ctx.tool.hook("execute.before", (ev: any) => {
      const reason = checkTool(ev.tool, ev.input, cwd)
      if (!reason) return
      log(`block tool=${ev.tool} session=${ev.sessionID} input=${JSON.stringify(ev.input).slice(0, 300)} :: ${reason}`)
      throw new Error(reason)
    })

    // Second layer: runs on every permission check that the rules did not
    // already deny, after rules and before the user is prompted.
    ctx.permission.hook("evaluate", (ev: any) => {
      if (ev.effect === "deny") return
      let reason: string | undefined
      for (const r of ev.resources ?? []) {
        if (typeof r !== "string") continue
        if (ev.action === "shell") reason = checkShell(r, cwd)
        else if (ev.action === "edit") reason = isSecretPath(r, cwd) || isProtectedWritePath(r, cwd) ? `Blocked by policy: editing '${r}' is not permitted.` : undefined
        else if (ev.action !== "external_directory" && pathLike(r) && isSecretPath(r, cwd)) reason = `Blocked by policy: '${r}' looks like a secret file.`
        if (reason) break
      }
      if (!reason) return
      log(`deny permission action=${ev.action} resources=${JSON.stringify(ev.resources).slice(0, 300)} :: ${reason}`)
      ev.effect = "deny"
      ev.message = reason
    })

    if (opts.redact !== false) {
      ctx.tool.hook("execute.after", (ev: any) => {
        if (ev.status !== "completed" || !ev.result) return
        ev.result = {
          ...ev.result,
          ...(ev.result.content === undefined ? {} : { content: redactContent(ev.result.content) }),
          ...(ev.result.output === undefined ? {} : { output: redactDeep(ev.result.output) }),
        }
      })
    }

    if (opts.scrubEnv !== false) {
      ctx.shell.hook("create.before", (ev: any) => {
        for (const k of Object.keys(ev.env ?? {})) if (SECRET_ENV_NAME.test(k)) delete ev.env[k]
      })
    }
  },
}
