# Sicon ADO Core

Shared Azure DevOps Git, pull-request, work-item, and build library for other Sicon plugins. There is no slash command.

Install from the Sicon Team Marketplace, then enable the plugin.

## Scope

ADO Core owns generic operations:

- Resolve on-premises ADO endpoints from `remote.origin.url`
- Query, resolve, and create pull requests
- List a repository's pull requests (`Get-AdoCorePullRequests` → `{ count; pullRequests }`, API objects unchanged). Callers choose status and branch filters. A further page after `-MaxPages` throws `AdoCoreResultTruncated` with the count read so far.
- Post general PR discussion threads (`New-AdoCorePullRequestThread`)
- List PR discussion threads, get one thread by id, reply without changing status, and set thread status
- Add or update a PR reviewer (`Set-AdoCorePullRequestReviewer -ReviewType Required|Optional`, default Required)
- Build PR web URLs
- Resolve authenticated-user metadata
- Get work items and comments; post or update discussion comments (`Add-AdoCoreWorkItemComment` / `Update-AdoCoreWorkItemComment` — `-Text` is **HTML, not Markdown**, so use `<p>`, `<table>`, `<ul>`/`<ol>`, `<strong>`, `<code>`); mention a recent commenter (`Get-AdoCoreWorkItemMention`)
- Batch-get work items (optional `-Fields` for a lean payload) and get work-item revisions
- Create and update work items (`New-AdoCoreWorkItem` / `Update-AdoCoreWorkItem`)
- Merge tags (`Update-AdoCoreWorkItemTags -Add` / `-Remove`); full replace stays on `-Fields System.Tags`
- List the project tag catalog (`Get-AdoCoreWorkItemTags` → `{ count; tags }`) and delete one catalog tag by id (`Remove-AdoCoreWorkItemTag -TagId`); distinct from `Update-AdoCoreWorkItemTags -Remove`, and neither decides whether a tag is unused
- Clone work items (`Clone-AdoCoreWorkItem`) with Related + Copied-from defaults
- Link work items to each other (`Add-AdoCoreWorkItemRelation`) or to pull requests (`-LinkCommits` optional)
- Attach files to work items
- Resolve build definitions and list builds
- Read a build timeline (`Get-AdoCoreBuildTimeline`) and one build log (`Get-AdoCoreBuildLog`); callers classify results
- List build logs with line counts (`Get-AdoCoreBuildLogs`) and read a line range (`Get-AdoCoreBuildLog -StartLine -EndLine`); callers choose which lines
- Escape and execute Wiql queries

It does not own Flyby lifecycle behavior, Nineyards message gating, branch selection, card wording, Approvals board policy, or agent commands.

## Usage

Other Sicon workflows load this library. There is no `/ado-core` command — do not run this plugin from chat. Dot-source and call helpers; do not read the full script into the agent context.
