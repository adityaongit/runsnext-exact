# Layout lines

The edges that rows, headers and controls align to on the Mac and the iPhone. The values live in `RunMetrics` in `Packages/RunsnextDesign/Sources/RunsnextDesign/RunType.swift`. Change a line there, never with a padding on a single row.

Set on 29 Nov 2026 in the gridlines pass on `design/gridlines`, and revised the same day when run rows became one line with a job track (`design/repo-strips`, see `docs/design.md`).

## Shared

- **Run rows start on the text line.** A run row has no leading glyph: the branch starts on the text line, and the run's status is the glyph inside its job track.
- **Trailing columns of a run row:** the time, at least `RunMetrics.timeColumn` wide (64pt), ends on the trailing line; the job track, `RunMetrics.trackWidth` (56pt), sits 10pt before it; deploy badges, or the Mac's hover actions in their place, come before the track. The tracks of a list form one column.
- **Status column:** `RunMetrics.statusColumn`, 14pt on the Mac and 16pt on the iPhone. Job rows, Run details action labels and the track's glyph centre in it.
- **Glyph gap:** `RunMetrics.glyphGap`, 8pt between the status column and the text.
- **Label line:** status column plus glyph gap. Job names and Run details action labels start here.
- **Action labels:** links and buttons that carry an icon use `RunColumnLabelStyle`, so the icon sits in the status column and the title sits on the label line.

## Mac workspace and menu-bar popover

| Line | Distance | Source |
| --- | --- | --- |
| Box line (hover box, row background) | 12pt from the list edge | List padding |
| Text line (branch names, section headers, the tally line, empty rows) | 20pt from the list edge | Box line plus `RunMetrics.rowInset` (8pt) |
| Label line (job rows, action labels) | Text line plus 22pt (14 + 8) | `statusColumn` + `glyphGap` |
| Trailing line (times, counts, chevrons) | 20pt from the right list edge | Box line plus `rowInset` |

Section headers, the pending-approvals header, approval rows, deploy-hold strips, "Load earlier activity" and empty rows all read `rowInset`. The repository header chevron is trailing-aligned in its frame, so it ends on the trailing line.

## iPhone run lists

| Line | Distance | Source |
| --- | --- | --- |
| Row text line (branch names) | 16pt inside the card | `RunMetrics.listRowInsets.leading` |
| Row trailing line | 14pt inside the card | `RunMetrics.listRowInsets.trailing` |
| Section headers and footers | 16pt, on the row text line | `runSectionInsets()` (leading only) |

Section headers and footers in run lists (Projects, Project details, Run details, Activity) use `runSectionInsets()` instead of the system's 20pt margin. Only the leading inset changes; vertical spacing stays the system's. Settings keeps the system's list margins.

## Known gaps

- Mac approval row: the trailing `•••` menu ends about 3.5pt short of the trailing line. The borderless AppKit menu ignores frame alignment.
- Mac Settings: the "Connect Provider" menu label and bordered buttons follow the system Form, which puts their box on the text line.
- iPhone: a header's chevron centre sits about 3pt left of the row disclosure centre. Both are system-drawn.
