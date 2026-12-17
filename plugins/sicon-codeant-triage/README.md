# codeant-triage — CodeAnt (ADO) PR comment validation + UAP scans

**codeant-triage** is an opt-in **user-scoped** contrib: `/codeant-triage` fetches CodeAnt findings from Azure DevOps, then walks **one finding at a time** (explain → treat → fix/confirm) → session rollup → finalize. Also ships slash-only UAP scan commands (dirty-file and workspace deep scan) that **do not** finalize or commit. **No org-baseline required** — install from any workspace with an on-prem ADO git remote, or from the **Sicon Team Marketplace** plugin.

**Recommended companion (optional):** [`personal-todo`](../personal-todo/) — deferred remediation backlog after Won't fix with remediation intent. Declared as pack.json `recommends` (warn-only at install; never blocks). CodeAnt Triage works fully without it. Probe user-pack `todo-add.md` or plugin `sicon-personal-todo`. Todo files load only after the user accepts a todo operation. The Fix → Promote path never prompts for todos.

## Commands

| Command | Purpose |
|---------|---------|
| `/codeant-triage` | Validate CodeAnt (ADO) PR comments (PR id or pasted Path/Comment blocks) |
| `/codeant-triage <PR#>` | Fetch findings for that PR, then linear per-finding loop |
| `/codeant-triage-uapscan` | Scan git-dirty files for in-scope UAPs; triage-like fix loop; **no** commit/finalize (**slash only**) |
| `/codeant-triage-uapscan <paths>` | Same, restricted to dirty files under the given paths |
| `/codeant-triage-uapscan-deepscan` | UAP-outer workspace scan (noise-excluded); AskQuestion fix-now vs report-only; **no** commit/finalize (**slash only**) |
| `/codeant-triage-uapscan-deepscan <paths>` | Same, narrowed to the given paths |

UAP scan commands have **no** NL trigger rule — invoke via slash (or an explicit workflow that calls the slash command).

## Silent triage (pr-clearance)

`New-CodeAntSilentTriageHandoff` builds the clearance specialist-port handoff (`Prompt` + `Skills`, ContractVersion `1`) for a Path group. `Invoke-CodeAntSilentTriage` validates **PreparedResults** after the specialist Task applies — same evaluation flavour as `/codeant-triage` (scoped UAPs, disposition as guidance, fix/dismiss/ask per finding) but **without** the noisy per-finding AskQuestion loop, finalize, commit, or ADO posts. `/pr-clearance` binds these as `New-SpecialistHandoff` / `Invoke-Specialist`; there is **no** new slash command.

Agent contract: [`codeant-silent-triage.md`](codeant-silent-triage.md) (also at `%USERPROFILE%\.cursor\packs\codeant-triage\codeant-silent-triage.md` after install). The specialist is a **separate Task**; the coordinator must not self-implement.

## Gate 1 (PR triage)

| Choice (tool id) | Label | Behaviour |
|------------------|-------|-----------|
| `fix` | Fix | Implement and confirm |
| `dont_fix` | Won't fix | Capture reason → ADO reply + WontFix |
| `defer` | Skip | No implementation, no ADO post |

Gate 1 never writes a UAP. Promotion remains separate and generalizability-based (Valid/Partial), including after Won't fix when the pattern is reusable.

## Finding sources (one fetch, two queues)

`Fetch-CodeAntPrFindings.ps1` reads the PR thread list once and parses it three ways: ADO **file threads**, the **Nitpicks** meta comment (each `####` suggestion's `path:line` link becomes a Path/Line/Comment finding), and the **Quality Gate Results** meta comment (per-gate table + collapsed File/Line detail tables). Triage works the suggestion loop (file + Nitpicks) first, then a security loop over `securityFindings`. `activeFindingCount` counts only suggestion findings (consumer compatibility): a PR is clear only when `activeFindingCount == 0` **and** `securityFindingCount == 0`.

File-thread `Comment` values are passed through `Get-CodeAntFindingCommentSubstance` so Fix-in-IDE / Skill / Prompt-for-AI-Agent / feedback chrome is stripped before interactive triage and silent handoff (Suggestion / Assessment / core prose kept). Nitpick titles and synthesised quality-gate comments are unchanged.

Security findings (`source/gate/path/line/type/confidence/status/resultsUrl/metaThreadId`) own no ADO thread. Fix proof is a re-review clearing the gate; a Won't fix posts **one** summary on the shared meta thread and Closes it — never a per-finding Resolve. The review port (`codeant-review-state.ps1`) normalises all three sources into one canonical finding list for pr-clearance; Nitpick/security rows carry `Source` + `MetaThreadId` and are completed via `Complete-CodeAntReviewMetaFindings`, not `Complete-CodeAntReviewFinding`. Everything runs ADO-only — no browser is ever required; `resultsUrl` is an evidence pointer for humans, never fetched by the loop.

## UAP Disposition

User catalog columns:

`ID | Scope | Repo | Pattern | Signals | Fix direction | Disposition | Enforced by`

| Disposition | Meaning |
|-------------|---------|
| **Blank** (or missing in an unmodified legacy 7-column catalog) | Standard UAP — no Won't-fix bias |
| **Populated** | Temporary handling guidance (preferred: `Recommend WontFix — <rationale>`). Later PR triage may recommend Won't fix and cite it; never auto-decides. |

**Does not** filter UAPs out of Scope-based loads. **Does not** change uapscan recommend/treat logic (PR Gate 1 only).

**Remediation complete:** clear the Disposition cell only (NL: *remediation complete for UAP-N*, *clear disposition on UAP-N*, …). Do not delete the UAP or profile rule. Optional personal-todo Done handoff may offer the same clear once.

When upgrading a legacy user catalog to the 8-column schema, pad every existing row with a blank Disposition cell. Do not leave 7-cell rows beneath the new header, because Markdown renders their **Enforced by** value as a Disposition.

## Install

From ai-devtools (org-baseline **not** required):

```powershell
.\bootstrap\Install-UserPack.ps1 -Pack codeant-triage
```

Installs to `%USERPROFILE%\.cursor\` (`~/.cursor/` on macOS/Linux). Reload Cursor after install. If `personal-todo` is not installed, install may warn (recommends) — safe to ignore.

Optional re-seed if **user** catalog or promote-preferences were deleted (does not recreate core — reinstall pack/plugin for that; does **not** touch profile `codeant-uap-*.mdc` rules). Init also migrates once from the legacy `~\.cursor\packs\codeant-triage\` user files:

```powershell
& "$env:USERPROFILE\.cursor\packs\codeant-triage\scripts\Initialize-CodeAntTriageCatalog.ps1"
```

Uninstall: `.\bootstrap\Uninstall-UserPack.ps1 -Pack codeant-triage`

`Install-RepoPack` **rejects** this pack (`installScope: user`).

## Catalog & promote stores (profile only)

**Mental model:** UAP = what to learn (+ optional temporary Disposition); prefs = optional extra step on promote (e.g. unit test); profile rule = soft path-glob overlay. **All three** are further filtered by ADO **remote id** (`Collection/Project/Repository` from `Get-CodeAntRepoScope.ps1`); local folder name is display-only. Promote AskQuestion: This repo / All repos (`*`).

| Path | Role |
|------|------|
| `%USERPROFILE%\.cursor\packs\codeant-triage\anti-patterns.core.md` | CAP-1/2 + AP-3/AP-6 baseline; Force-overwritten on install (plugin: `content/anti-patterns.core.md`) |
| `%USERPROFILE%\.cursor\codeant-triage\anti-patterns.user.md` | Promote-append (`UAP-*` with Scope, Repo, Disposition); seeded by init; **survives reinstall** |
| `%USERPROFILE%\.cursor\codeant-triage\promote-preferences.json` | Scoped defaults (`defaultsByScope`) + actions; seeded by init; **survives reinstall** |
| `%USERPROFILE%\.cursor\rules\codeant-uap-*.mdc` | Optional Gate B rules (`codeantRepo` + globs); agent-created; **user-owned — not pack-managed; survives reinstall** |

On engage, apply only UAP / prefs / profile rules where Scope/`codeantRepo` is `*` or the current remote. Legacy UAP rows missing Scope count as `*`. Missing Disposition column = blank. No product-repo anti-pattern overlay or triage tooling under product `.cursor/`. Product unit-test source from a promote follow-up is fine.

## Scripts

```powershell
$paths = (powershell -NoProfile -File "$env:USERPROFILE\.cursor\packs\codeant-triage\scripts\Get-CodeAntTriagePaths.ps1" -Json) | ConvertFrom-Json
$triage = $paths.scriptsRoot
powershell -NoProfile -File "$triage\Get-CodeAntRepoScope.ps1"
powershell -NoProfile -File "$triage\Fetch-CodeAntPrFindings.ps1" -PullRequestId <id> [-Json]
powershell -NoProfile -File "$triage\Post-CodeAntPrThreadReply.ps1" -PullRequestId <id> -ThreadId <t> -ParentCommentId <c> -Reply '**Issue:** …`n**Fix:** …' [-Resolve | -Status WontFix]
powershell -NoProfile -File "$triage\Clear-CodeAntRetriggerThreads.ps1" -PullRequestId <id> [-Json]
powershell -NoProfile -File "$triage\Get-CodeAntPromotePreference.ps1" [-RemoteId '<id>']
powershell -NoProfile -File "$triage\Set-CodeAntPromotePreference.ps1" -AddAction -Id unit-test -Label 'Generate a unit test' -Prompt 'Generate a unit test?' -Scope '*' -SetAsDefault
powershell -NoProfile -File "$triage\Test-CodeAntPrFetch.ps1" -PullRequestId <id>
powershell -NoProfile -File "$triage\Test-CodeAntUapDispositionSchema.ps1"
powershell -NoProfile -File "$triage\Test-CodeAntReviewState.ps1"
powershell -NoProfile -File "$triage\Test-CodeAntTriagePaths.ps1"
```

Requires Windows integrated auth to on-prem Azure DevOps (`UseDefaultCredentials`) and a TFS-shaped `remote.origin.url`.

## Reliability

| Tier | What |
|------|------|
| **G1** | Slash commands + fetch/post/disposition-schema/path scripts (user pack `~\.cursor\packs\codeant-triage\scripts\` or plugin `scripts/`) |

**Commit messages (finalize — `/codeant-triage` only):** subject + body (+ optional `#NNNNN` only). Never `Co-authored-by` or email addresses — honors the user's attribution exception for this pack. UAP scan commands never commit.

**Finalize hygiene:** on **resolve** / **reply-only**, clear Active CodeAnt **request** threads (`@codeant-ai: review` / `#codeant-ai: review`) so leftover triggers do not block ADO autocomplete. **commit-only** does not clear them.

**Agent-flow smoke (manual):** Won't-fix reason → ADO Fix line (bare won't fix reuses Recommendation; embedded reason in chat/text skips re-ask); todo offer only when personal-todo installed + remediation intent; Fix path has no todo prompts; clear Disposition leaves UAP row.

**Not guaranteed:** agent verdict quality, AskQuestion UX, catalog promote correctness, Disposition recommend quality, optional todo handoff, UAP scan completeness, commit/push on finalize, Code Ant author-name stability, non-TFS remotes. See `pack.json` `reliability.nonGuaranteed`.

## Layout after install

| Path | Role |
|------|------|
| `%USERPROFILE%\.cursor\commands\codeant-triage.md` | PR triage slash command |
| `%USERPROFILE%\.cursor\commands\codeant-triage-uapscan.md` | Dirty-file UAP scan (slash only) |
| `%USERPROFILE%\.cursor\commands\codeant-triage-uapscan-deepscan.md` | Workspace UAP deep scan (slash only) |
| `%USERPROFILE%\.cursor\rules\codeant-triage-triggers.mdc` | PR triage trigger loader (not uapscan) |
| `%USERPROFILE%\.cursor\packs\codeant-triage\README.md` | This file (user pack) |
| `%USERPROFILE%\.cursor\packs\codeant-triage\uapscan-fix-loop.md` | Shared no-finalize fix loop |
| `%USERPROFILE%\.cursor\packs\codeant-triage\codeant-silent-triage.md` | Silent triage agent contract (pr-clearance) |
| `%USERPROFILE%\.cursor\packs\codeant-triage\anti-patterns.core.md` | Core catalog (managed) |
| `%USERPROFILE%\.cursor\codeant-triage\anti-patterns.user.md` | User catalog (init-seeded) |
| `%USERPROFILE%\.cursor\codeant-triage\promote-preferences.json` | Promote prefs v2 (init-seeded) |
| `%USERPROFILE%\.cursor\packs\codeant-triage\templates\` | Stubs for init (user md, prefs) |
| `%USERPROFILE%\.cursor\packs\codeant-triage\scripts\` | Fetch / post / scope / prefs / smoke / disposition schema / paths / init |

## Other contribs

- **Available packs** — shipped table in the **ai-devtools** repo at `contrib/README.md`
- **Installed packs** — `%USERPROFILE%\.cursor\tooling.lock.json`
