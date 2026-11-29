# Design identity

runsnext started from Build Notifier's menu-bar panel and kept its layout: an app-name header, repository cards, two-line rows led by a status dot, and an "Updated · Quit" footer. On 29 Nov 2026 the Mac menu, the workspace and the iPhone app moved to a look of their own. This page records what that look is, so later changes keep it. Edges and column widths are in `docs/layout-lines.md`; values live in `Packages/RunsnextDesign`.

## The signature: the job track

Every run is drawn as its pipeline (`RunTrack`, `RunTrackModel`). Jobs with the same status in a row share one segment, sized by how many jobs it holds. The run's status glyph sits at the job the run reached: the failed job, the approval gate, the running job, or the end of a finished run. Jobs that have not started sit on the rail. A run that sends no job list (a Vercel deployment, or an older cache) is one segment, with the glyph after it when finished and before it while still going.

The glyph keeps a distinct shape per status, so the track never depends on color alone, and its accessibility label says where the run stopped ("Job 3 of 5, Failed").

## Surfaces

- **Status line first.** The menu, the workspace's Projects and the iPhone's Projects open on the tally of the watched branches (`RunTallyLine`: "1 needs you · 1 running · 1 failing · 3 passing"), with how fresh it is under it. Counts carry their status color; words stay in text color.
- **Repository strips.** Runs stay grouped by repository ("API · CircleCI"), one line per branch: the branch, its tags, then deploy badges, the track and the time. Who pushed what is in the Mac tooltip and in Run details; run histories (Project details) keep it as a second line.
- **No footer.** The menu's gear opens Settings, Open Workspace and Quit; Open Workspace also has its own header button.
- **No rules between repositories.** Spacing and the repository line separate them.

## Type and color

- **Branch names are monospaced** (`RunType.branch`, `branchTitle`, `branchMeta`), at 13pt on both platforms in rows. Pull request numbers use `tagMono`. Project names and prose stay in the system font.
- **Accent:** the icon's cyan (`Palette.accent`), deep on light surfaces for 4.5:1 text and bright on dark ones. Filled buttons use `Palette.accentFill` and the AccentColor assets, dark enough for white labels.
- **Environments:** devnet stays violet; sigma is magenta (the icon's other neon), so neither reads as the accent.
- **Pull requests** are accent text with the pull glyph, not a filled capsule.

## Keep out

These belong to Build Notifier's look; do not bring them back:

- a leading status dot on run rows;
- the app icon and name as the menu's header;
- an "Updated … · Quit" footer;
- blue filled capsules for pull request numbers;
- separator rules between repository sections;
- shimmering branch names while a run is in progress.
