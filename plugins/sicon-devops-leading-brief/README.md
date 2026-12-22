# Sicon Devops Leading Brief

Devops Leading Brief — ADO card context via /DLB; fat chat + thin brief with In tip / Out of tip / Blast radius / Prove notes; implement inline by default (Superpowers only when pinned); tip-close = repo-toolkit checks (e.g. typesetter format/lint when declared) + hard static floor then Prove; implement then ships and clears the PR to quiet without prompts and never merges (clearance is skipped with a warning when not installed); implement, no PR stops after the security review; a cherry to another version line clears both PRs as a pair

Install from the Sicon Team Marketplace, then use `/DLB` in chat.

## What lives where

| Concern | Source of truth (contrib) | Installed runtime path |
|---------|---------------------------|------------------------|
| `/DLB` slash | `adapters/cursor/commands/DLB.md` | Plugin `sicon-devops-leading-brief` (or profile `commands/DLB.md`) |
| DLB skill body | `adapters/cursor/skills/devops-leading-brief/SKILL.md` | **Plugin-first:** `plugins\sicon-devops-leading-brief\…` or newest under **`plugins\marketplaces\`** / **`plugins\cache\`**; dogfood `%USERPROFILE%\.cursor\skills\devops-leading-brief\SKILL.md` only if no plugin |
| Trigger rule | `adapters/cursor/rules/dlb-triggers.mdc` | Plugin or profile `rules/dlb-triggers.mdc` |
| Pack README | `content/README.md` | Plugin content or dogfood `%USERPROFILE%\.cursor\packs\devops-leading-brief\README.md` |
| Timesheet surface cues | `content/approvals-timesheet-surface-cues.md` | Dogfood `%USERPROFILE%\.cursor\packs\devops-leading-brief\approvals-timesheet-surface-cues.md` (plugin content root if shipped) |

This pack’s `content/` holds the README plus thin optional cue files (e.g. timesheet surface cues); adapters carry the Cursor surfaces. Prefer Team Marketplace plugin `sicon-devops-leading-brief` over packs dogfood.

## Commands

| Command | Purpose |
|---------|---------|
| `/DLB <id>` | Brief — findings + Enrich; write thin brief file; stop |
| `/DLB <id> implement` | Implement **inline** (Superpowers only if pinned), then commit, push, PR, CodeAnt and `/pr-clearance` **to quiet** (warn + skip when clearance is not installed). No prompts between steps; never merges |
| `/DLB <id> implement, no PR` | Same, stopping after the security review: no commit, push or PR |

After a brief, reply `implement` or `implement, no PR`; there is no need to repeat the slash command.

**Behaviour change (0.7.0):**

- `implement` now ships and clears by default. Before, it stopped and asked. Use `implement, no PR` (or `hold` / `skip ship`) when you want code only.
- The separate all-in keyword is gone, with no alias. `implement` does that job.
- Commit and PR wording is drafted and used without asking. Optional hardening from the security scan is ignored; every medium+ finding is still fixed or stops the run.
- New stop: DLB does not edit when it could not reproduce the problem or the cause is not established.
- New paired cherry flow, below.

**Paired cherry (0.7.0+):** ask for a cherry to another version line and DLB opens both PRs, then clears them one at a time: origin, carry fixes across, second PR, carry fixes back together, origin again. If that last pass finds something safe and bounded, it gets one extra lap. Anything beyond that stops with both branches matching and the finding left open. Judgement calls are asked once and applied to both, dismissals carry across unless there is new evidence, and a cherry conflict stops and asks. Finished means both PRs are quiet on their latest commits with matching product changes.

**Tip close (implement):** after product code, before Prove and ship — run matched write-root toolkit `engage: "check"` (`phase: "tip-close"`) entries in catalog order (e.g. `typesetter:format` → `typesetter:lint` via on-demand Dual Resolve + silent scripts/`-Fix`; never `/format-ready` / `/lint-ready` ask UX; skip quietly if none declared) → hard static floor → Prove. Engine none / NO-GATE → quiet pass (no per-run nag). Static floor: .NET = `dotnet build` / `msbuild` touched projects with errors-only output (`-nologo -v:minimal '-clp:ErrorsOnly;Summary'`; first 60 lines on failure) (all Fix-in lines, including **270**); Hub/TS = first present `package.json` script among `typecheck` → `check:types` → `tsc` only (do not invent `tsc --noEmit`; Vitest ≠ typecheck). Missing floor tool → honest pass. Amend after tip-close → re-enter from toolkit tip-close checks.

**Prove / Fix-in:** new unit-test *files* only when card **Fix in** is **270** (mainline). Fix-in **260** (and other non-270) → build + existing splash tests only. Cherry to another version → product paths by default (omit `*Tests*`, `*.test.*` / `*.spec.*`, `__tests__/**`, and project-file churn unless Join).

**Visual Prove captures (0.6.7+):** when pass or fail depends on what a page shows, save the capture under `{writeRoot}/.cursor/dlb-briefs/{id}/` only after `git check-ignore` confirms that folder is ignored (add a local `.git/info/exclude` line and re-check if it is not). If it is still not ignored, save under the OS temp folder and cite that path. Read the saved file and cite the path in chat and the thin brief. Do not embed the image unless the user asks. Attach it to the DevOps card only when asked. Same rule for Hub and Approvals.

**Thin Brief fences (0.6+):** the implementer file’s single **Brief** block labels **In tip**, **Out of tip**, **Blast radius**, **Splash**, and **Prove notes** (plus weak-AC fences when AC/description is thin). Blast radius is always written before first edit (hosts/shared load path when the tip changes a path; otherwise one-line “no adjacent risk” with why). Out-of-tip perf/alignment/drive-by stay off this tip without a prompt to widen it; path prerequisites of the chosen path stay in tip. No azgit refine/triage MCP from DLB.

**Points smell (0.6.1+):** fat-chat only. When `Microsoft.VSTS.Scheduling.StoryPoints` is set **and** blast radius / tip fan-out already looks mismatched, emit one Subjective line; Enrich ask only if the answer would change In tip / Splash. Silence when points are unset or look consistent. Not a gate, not thin-brief content, not tip-broaden authority.

**Approvals-in-Hub pre-brief (0.6.2+):** when Hub + Approvals menu/signals appear on the card, Read Hub `devtools/org/hub/approvals-in-hub.md` if present; else local org-hub contrib if available (`packs/org-hub/…` or installed user pack). Not a whole Hub org-pack load. Menu/screenshot product node beats Found-in assembly names; Approvals-in-Hub uses WAP settings, not Platform/Orders purchase requisitions.

**Timesheet surface cues (0.6.4+):** optional Findings sharpen only. Pre-filter = card/Paths already obviously timesheet-related; hard gate = digest/Halo **image URL**(s) (ADO keeps imgs as `[image: url]` — that counts). Download+Read image(s); only if timesheet **entry** chrome is confirmed, Read `approvals-timesheet-surface-cues.md` once. Soft-miss / skip otherwise. Not a gate; not keyword-only.

**Org pack load — org-approvals (0.6.6+):** when the write root locks `org-approvals` or has `devtools/org/approvals/` backed by the installed pack manifest (bare directory presence alone is not provenance), select org-managed Approvals loaders by glob ∩ Paths and Read those dests (`api-data-context`, `catch-clauses`, `public-xml-summaries`, `sage-clock-datetime`, `webforms-member-qualifiers`, `local-web-config`). Approvals **260** / baseline-only write roots are a soft miss (`Org packs: none`) — do not auto-install and do not fail the tip.

**Non-goals of tip-close:** nineyards format/lint composition; adding ESLint/analyzer rules to product repos; changing slash ask-first UX for `/format-ready` / `/lint-ready`.

## Make implementers engage my skills / Tasks

DLB (and other implementers such as autonomous-dev) do **not** hardcode product agents. The write-root catalog is **shared**: .cursor/agent-implementation-toolkit.json. Three tiers:

### Skills (always via write-root catalog)

1. Install DLB (plugin).
2. Add `{writeRoot}/.cursor/agent-implementation-toolkit.json` with `engage: read` rows.
3. Done — when `when.globs` hit brief Paths, DLB **Reads** those skills/docs. **No** profile allowlist.

### Tasks (catalog + profile allowlist)

Unattended implement can spawn Tasks **only** when you opt in on your machine:

1. Same catalog with `engage: task` + `agent` (agent definition must already exist under the write root).
2. Create `%USERPROFILE%\.cursor\agent-implementation-toolkit-allowlist.json` listing agent names you trust to auto-spawn:

```json
{ "agents": ["foreman", "devexpress-data-shape-review", "devex-guru"] }
```

3. A product PR **cannot** enlarge this list — only your profile can. Missing allowlist → skills/`read` still work; **no** Task spawn from the catalog.

| `engage` | Needs toolkit row | Needs profile allowlist | Behaviour |
|----------|-------------------|-------------------------|-----------|
| `read` | yes | **no** | Read path-allowlisted files under `.cursor/skills\|agents\|rules/`, `devtools/org/`, `docs/` |
| `check` | yes | **no** | At `phase` (default `tip-close`, after code fixes and before Prove): run allowlisted built-in check (`typesetter:format`, `typesetter:lint`) — no raw shell commands in repo JSON |
| `task` | yes | **yes** | After product decisions + branch: spawn Task if allowlisted **and** on-disk agent exists |

**You do not need to change the skill/agent itself** for discovery. Keep normal `SKILL.md` / agent definitions; point the catalog at them; add Task names to your profile allowlist only if you want auto-spawn.

Minimal catalog examples:

```json
{
  "version": 1,
  "entries": [
    {
      "id": "new-document-type",
      "kind": "convention",
      "engage": "read",
      "paths": [".cursor/skills/new-document-type/SKILL.md"],
      "when": { "globs": ["**/DocumentTypes/**", "**/*DocumentType*.cs"] },
      "required": false
    },
    {
      "id": "stack-builder",
      "kind": "build",
      "engage": "task",
      "agent": "foreman",
      "when": { "globs": ["**/API/Controllers/**", "**/Repositories/**"] },
      "required": false
    }
  ]
}
```

Notes:

- Same catalog shape works in Approvals, Hub, Manufacturing, Platform — only the rows differ.
- Do **not** list PreCursor/Mobius (or other disabled gates) unless you want them engaged.
- DLB does **not** auto-create the catalog or the profile allowlist on first engage. Copy from this README when you opt in.
- Residual risk: allowlist is by **name**; a later PR can change that agent’s body — treat write-root agent PRs as trusted once you allowlisted the name.
- Full field rules live in the skill § **Repo toolkit load**.

## Reliability

Supported contract: `/DLB` + skill + triggers; pack dogfood **requires** `ado-core`. Repo-toolkit `engage: "check"` rows (e.g. `typesetter:format` / `typesetter:lint`) resolve on demand during tip-close (fail closed when `required: true` or when a running check reports issues). Write-root format/lint/build engines may be absent (NO-GATE / honest static pass). ADO/Halo quality and ship-chain success remain agent- and environment-dependent.

## Reason for existing

Packages ADO leading-brief as its own contrib so teams can brief and implement in-agent with a durable thin brief file and take the change through to a quiet pull request.

## Other contribs

- **Available packs** — `contrib/README.md` in ai-devtools
- **Installed packs** — `%USERPROFILE%\.cursor\tooling.lock.json`

## Attribution

Author / Maintainer: Rudolf Bothma `<rudolf.bothma@sicon.co.uk>`
