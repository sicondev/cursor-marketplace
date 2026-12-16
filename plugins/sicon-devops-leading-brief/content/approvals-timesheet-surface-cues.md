<!-- contrib-managed: devops-leading-brief — source: ai-devtools/contrib/devops-leading-brief/ — prefer PR there -->

# Approvals timesheet entry — surface cues

Thin cue file for DLB. **Read only when** the brief already has a timesheet **entry** screenshot in the ADO/Halo window (after cheap timesheet pre-filter). Do not load on keyword alone. Not a full org-pack load.

## Surfaces (entry only)

| Id | Page | Strong chrome |
|---|---|---|
| **A Detailed** | `TimesheetWeekView.aspx` | Menu **Current Timesheet (Detailed)**; panel **Timesheet Entry**; tab **Project Entry** |
| **B Rapid** | `TimesheetWeekBatchView.aspx` | Menu **Current Timesheet (Rapid)** or sole Current Timesheet; panel **Rapid Timesheet Entry**; tab **Time** |
| **C Sage week** | `SiconTimesheetView.aspx` | Sole **Current Timesheet**; page **Timesheet**; tab **Time**; **Sage Database** / **Enter timesheet for** |
| **D Sage entry** | `SiconTimesheetEntryView.aspx` | Same sole menu; tab **Timesheet Entry**; **New Allowance line**; **Breaks** / **Timesheet Actual** |

List / approve / report screens are **out of scope** for this file (they may only route into A–D).

## Cue → likely settings

| Cue | Likely |
|---|---|
| Both **(Detailed)** and **(Rapid)** in menu | Sage timesheets **off**; user type has **Submit** + **Submit Rapid** |
| Sole **Current Timesheet** + Sage Database chrome | `JCUseSiconSageTimesheets` **on** + costing **Job Costing** (`UsingSageTimesheets`); Rapid unavailable |
| **D** chrome (Allowance / Breaks / Actual) | Also `TSUseSiconTimesheetEntry` **on** |
| **C** chrome (week grid, Time tab, no Entry/Allowance) | Sage timesheets on; entry mode **off** |
| **Job Level** (or JC phase/stage column) | Costing **Job Costing** (+ substages in Sage) |
| Almost no Project columns; still A/B | Costing **None** (or WO-only columns on Detailed) |
| Day cell `8.16` / decimal spin | Company format **Decimal** (on **D**, prefer employee work-pattern quantity type) |
| `HH:mm` duration cells | **Hours and Minutes** |
| Start / Finish pair per day | **Start and End Time** (or **D** work-pattern Time) |

## WebAPI

| Surface | WebAPI for entry load/save? |
|---|---|
| A / B / C | **No** — dropdowns + save are SQL; do not chase WebAPI for grid bugs |
| D | **Yes** for line/break load + line save; page may open with empty grid / disabled Save when health check failed |

## Version overlays

Layouts drift by Fix-in / Planned Release. Use **stable** rows above first. When version is known, prefer cues verified on that line; do not assume 270 chrome on a 260 card (or the reverse).

| Line | Notes (curate as screenshots land) |
|---|---|
| **260** | Sage week Grid2 often shows Type / Project/Case/WO / Header/Item/Operation (e.g. 23460-class) |
| **270** | Detailed may show Job Level / Project Header / Project Code naming (e.g. 23631-class) |
| **Unknown** | Stable cues only; mark version-sensitive column names low confidence |

## After Read

One Findings crumb, e.g. `Timesheet surface: C Sage week; likely UsingSageTimesheets; entry mode off; format=Decimal; WebAPI n/a`. Prefer screenshot over card prose when they conflict. Then continue the brief.
