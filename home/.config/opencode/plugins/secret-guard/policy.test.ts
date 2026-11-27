import { describe, expect, test } from "bun:test"
import os from "node:os"
import { isProtectedWritePath, isSecretPath, redact, shellPublishViolation, shellReadsSecret } from "./policy.ts"
const cwd = "/repo", H = os.homedir()
describe("isSecretPath", () => {
  for (const p of [".env","./.env","apps/api/.env.local","/x/.env.production","prod.env",".envrc","certs/tls.key","server.pem","~/.ssh/config",`${H}/.ssh/id_ed25519`,"id_rsa",`${H}/.aws/credentials`,"secrets.yaml","credentials.json","gcp-service-account.json",`${H}/.local/share/opencode/auth.json`,".npmrc",".netrc","/proc/self/environ","infra/prod.tfvars",`${H}/.config/gh/hosts.yml`])
    test(`blocks ${p}`, () => expect(isSecretPath(p, cwd)).toBe(true))
  for (const p of [".env.example","apps/.env.sample",".env.template","src/env.ts","src/secrets.ts","id_rsa.pub","README.md","src/keyboard.tsx","environment.d.ts","token.ts",`${H}/.config/opencode/opencode.jsonc`])
    test(`allows ${p}`, () => expect(isSecretPath(p, cwd)).toBe(false))
})
describe("shellReadsSecret", () => {
  for (const c of ["cat .env","head -n5 apps/api/.env.local","source .env && npm start","cat .en*","cat ~/.ssh/id_*","grep KEY .env.production","docker run --env-file=.env x","env","printenv","ls && env | grep KEY","cp .env /tmp/x","base64 < .env","less ~/.aws/credentials"])
    test(`blocks: ${c}`, () => expect(shellReadsSecret(c, cwd)).toBeTruthy())
  for (const c of ["cat .env.example","npm test","env FOO=1 node x.js","git status","cat src/env.ts","ls -la","grep -r token src/","echo secret","cat *.md"])
    test(`allows: ${c}`, () => expect(shellReadsSecret(c, cwd)).toBeUndefined())
})
describe("shellPublishViolation", () => {
  for (const c of ["git push","git push origin main","git push --force-with-lease","git -C /repo push","git --no-pager push","git commit -m x && git push","bash -c 'git push'","sh -c \"git push -u origin HEAD\"","gh pr create --fill","gh pr merge 12","gh pr ready","gh api repos/o/r/pulls -f title=x","gh api -X POST repos/o/r/issues","gh api --method=PATCH repos/o/r","gh repo create foo","gh release create v1","sudo rm -rf /","(cd x; git push)","hub pull-request"])
    test(`blocks: ${c}`, () => expect(shellPublishViolation(c)).toBeTruthy())
  for (const c of ["git status","git commit -m 'push fix'","git log --oneline","git pull","git fetch","gh pr view 12","gh pr list","gh pr diff 3","gh pr checks","gh api repos/o/r/issues","git stash push","npm run push-docs","git-push-helper --dry"])
    test(`allows: ${c}`, () => expect(shellPublishViolation(c)).toBeUndefined())
})
describe("isProtectedWritePath", () => {
  test("guard config", () => expect(isProtectedWritePath("~/.config/opencode/opencode.jsonc", cwd)).toBe(true))
  test("guard plugin", () => expect(isProtectedWritePath(`${H}/.config/opencode/plugins/secret-guard/policy.ts`, cwd)).toBe(true))
  test("project file", () => expect(isProtectedWritePath("src/index.ts", cwd)).toBe(false))
})
describe("redact", () => {
  test("env assignment", () => expect(redact("API_KEY=abcd1234efgh\nPORT=3000")).toBe("API_KEY=[REDACTED]\nPORT=3000"))
  test("github token", () => expect(redact("token ghp_" + "a".repeat(36))).toBe("token [REDACTED GITHUB TOKEN]"))
  test("url creds", () => expect(redact("postgres://user:hunter22@db:5432/x")).toBe("postgres://user:[REDACTED]@db:5432/x"))
  test("private key", () => expect(redact("-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----")).toBe("[REDACTED PRIVATE KEY]"))
  test("keeps code", () => { const code = "const token = getToken()\nconst apiKey = process.env.API_KEY\nGITHUB_TOKEN: ${{ secrets.GH }}\nauthor: 'me'"; expect(redact(code)).toBe(code) })
})
