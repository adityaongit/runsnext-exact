# Android design: runsnext in Material 3

The design direction for the Exact app's Android screens, and the record of how it was built. iOS keeps the native grouped-list look of the SwiftUI app (`docs/images/*.png`); this file is about Android.

## Design read

An **Operate** surface. A developer opens runsnext to answer three questions fast: is anything waiting on me, is anything broken, and is my branch live. Clarity and speed come first. The app follows [Material 3](https://m3.material.io/), **M3 Expressive** and Google's own apps (Android 16 Settings, Play Console), and spends its boldness in two places only:

1. the **Needs you** strip on Projects (deploy holds, approvals, failures), and
2. the **status hero** on Run details.

Everything else (repository groups, rows, settings) stays quiet: segmented tiles on surface tones, one type family, icons and chips for meta, no decoration.

## What Google does

The bar is Google's own apps: Android 16 Settings (Material 3 Expressive), Play Console (releases, statuses, approvals), Gmail, Google Home, Wallet, Pixel Weather, Fitbit. The patterns below are the ones this app copies, with the sizes from [m3.material.io](https://m3.material.io/) and Compose Material 3 (`TopAppBar`, `ListItem`, `SegmentedListItem`, `NavigationBar`, `FloatingToolbar`), checked against the emulator's own Settings screenshots (`app/.screens/ref/`). That emulator runs Android 15 (API 35), whose Settings predates Expressive, so the segmented-list numbers (2 dp gap, 20 dp outer and 4 dp inner corners) come from Compose's `SegmentedListItem` / `ListItemDefaults.SegmentedGap` and the open-source M3E ports, not from a measured Android 16 screen.

| Pattern | What Google does | Sizes and roles |
| --- | --- | --- |
| **Large flexible top app bar** | Root screens open with a big headline under a 64 dp row of actions. Scrolling moves the headline away; the small title fades into the 64 dp row and the row takes the scrolled container colour. Settings and Gmail put the account avatar trailing in the bar. | 64 dp row + headline block (152 dp expanded). Headline: display small 36/44 (Settings) or headline medium 28/36. 16 dp start inset. Scrolled colour `surfaceContainer`. Avatar 32 dp in a 48 dp target. |
| **Medium flexible bar on pushed screens** | Back arrow leading, actions trailing, a medium title under it that collapses into the row. | 64 dp row, title headline small 24/32, 48 dp targets. |
| **Segmented list groups (Expressive)** | Android 16 Settings: every list item is its own tile, the tiles of a group 2 dp apart. The group's first tile has large top corners, the last large bottom corners, inner corners small. Section headers in `primary`, title small, 16 dp inset, close to their group. | Gap 2 dp (`ListItemDefaults.SegmentedGap`). Outer corners 20 dp, inner 4 dp. Tile `surfaceContainer` on `surface`. One-line 56 dp, two-line 72 dp, 16 dp horizontal padding, 16 dp leading-to-text gap, leading icon 24 dp or avatar/disc 40 dp. Header 16 dp start, 20 dp above, 8 dp below. |
| **Status cards (Play Console)** | A release card: status as a tonal container with an icon, the key fact in emphasized type ("Rollout halted", "Pending review"), what it is under it, and the primary action on the card. | Container 24 to 28 dp corners, 16 to 20 dp padding, icon in a 40 to 48 dp shape, title emphasized (weight 500 to 600), action buttons 40 dp tall (48 dp target) at the card's end. |
| **Button groups** | Expressive button groups: a primary filled button with a secondary tonal or outlined one, connected or 8 dp apart; the overflow lives in the top bar's three-dot menu. | 40 dp buttons (Expressive small), full-round, label large. 8 dp between. |
| **Switches** | M3 switch: a check icon in the thumb when on. | 52 by 32 dp track, thumb 24 dp on, `primary` track. |
| **Flexible navigation bar** | Expressive replaces the 80 dp bar with a shorter flexible one: icon over label, filled icon and a pill behind it when selected, outlined icon when not. | 64 dp tall, pill 56 by 32 dp in `secondaryContainer`, icon 24 dp, label medium 12/16, selected label `onSurface` emphasized. |
| **Extended FAB** | Primary action of a detail screen, bottom end, collapses on scroll. | 56 dp, 16 dp corners, `primaryContainer`, 16 dp from edges. |
| **Emphasized type** | Expressive adds emphasized weights for the one thing that matters on a screen: a status, a number, a name. | Emphasized = one weight step up (500 to 600); numbers in tabular figures. |
| **Icons** | Material Symbols, Rounded, one weight, filled for selected or status, outlined otherwise. | 24 dp in lists and bars, 20 dp in buttons, 16 to 18 dp in chips. |

What Exact can and cannot do about each is listed under "Exact limitations hit" at the end; where Exact has no built-in, this app builds the pattern from boxes, roles, radii and scroll-driven animations.


## Principles

- **Status is a colour role plus an icon plus a word.** Never colour alone. Each status has a container, an on-container ink, an accent and a Material Symbol (table below).
- **Boldness in two places only:** the *Needs you* block on Projects and the status hero on Run details. The hero is the only tinted, 28 dp surface; the *Needs you* cards sit on `surfaceContainerHigh` and keep the status colour on their leading badge, so the block is loud by position and badge, not by a wall of amber. Everything else is a quiet segmented list on `surfaceContainer`.
- **Ask before what ships or stops a workflow.** Deploy, Approve and Reject open a basic dialog first; Retry and Cancel workflow act on one tap, as on iOS.
- **Meta is carried by icons and chips**, not "A · B · C" strings: a person glyph for the author, the merge glyph for a pull request, a clock for time, a tonal chip for a live environment.
- **One action name end to end.** The button says *Deploy*, the snackbar says *Deployed release/2.15 to sigma*. Approve then Approved, Reject then Rejected, Retry then Retry requested, Cancel workflow then Workflow canceled, Copy branch name then Copied.
- **Sentence case everywhere.** No tracked capitals, no eyebrows, no middle-dot strings.

## Colour roles

Surfaces, text, the accent, the navigation bar and buttons come from the device's **dynamic colour**. Exact resolves Material's roles on the device; the names below are what this app writes:

| Written | Material role | Used for |
| --- | --- | --- |
| `Canvas`, `-exact-background` | `surface` | page |
| `-exact-secondary-grouped-background` | `surfaceContainer` | list tiles, the navigation bar |
| `-exact-tertiary-grouped-background` | `surfaceContainerHigh` | search bar, leading icon discs, the scrolled top app bar |
| `-exact-label` / `-exact-secondary-label` | `onSurface` / `onSurfaceVariant` | text, icons; `-exact-label` fill with `-exact-background` ink is the snackbar's inverse surface |
| `-exact-separator` | `outlineVariant` | unselected filter chip outline |
| `AccentColor` / `AccentColorText` | `primary` / `onPrimary` | section headers, the avatar, running accents |
| `ButtonFace` | `secondaryContainer` | selected chip and navigation pill, running status container, extended FAB |

Exact does not let an author name `primaryContainer`, `tertiaryContainer`, `errorContainer` or `surfaceBright`, and refuses `color-mix` over a platform role off the web. Build statuses therefore use **Material custom colours** (fixed tonal palettes: tone 40 / 90 / 10 in light, 80 / 30 / 90 in dark, as Material's extended colours are made), declared in `app/app.forma`:

| Status | Word | Material Symbol (Rounded) | Container (light / dark) | On container | Accent |
| --- | --- | --- | --- | --- | --- |
| Succeeded, fixed | Succeeded | `check_circle` | `#BCF0B4` / `#235024` | `#002204` / `#BCF0B4` | `#3B6939` / `#A1D39A` |
| Failed, timed out | Failed | `cancel` | `#FFDAD6` / `#93000A` | `#410002` / `#FFDAD6` | `#BA1A1A` / `#FFB4AB` |
| Needs approval (hold) | Needs approval | `pause_circle` | `#FFDDB3` / `#633F00` | `#291800` / `#FFDDB3` | `#825500` / `#FFB951` |
| Running, queued | Running | `autorenew` | dynamic `secondaryContainer` | `onSurface` | dynamic `primary` |
| Canceled, not run | Canceled | `do_not_disturb_on` | `surfaceContainerHigh` | `onSurfaceVariant` | `onSurfaceVariant` |

Running keeps the dynamic scheme so the app still looks like the person's phone; the three fixed palettes are the ones whose meaning must not move with the wallpaper.

## Type

Roboto, Material's type scale, as `style` blocks in `app/material.contract`, in `rem` so they follow the font-size setting. *Emphasized* is one weight step up, the Expressive way of marking the one thing that matters.

| Role | Size / line | Weight | Used for |
| --- | --- | --- | --- |
| Display small | 36 / 44 | 400 | Large top app bar headline (Projects, Activity, Settings), sign-in wordmark |
| Display small, emphasized | 36 / 44 | 500 | The run's duration in the hero |
| Headline medium, emphasized | 28 / 36 | 600 | The run's status word in the hero |
| Headline medium | 28 / 36 | 400 | Project screen headline |
| Title large, emphasized | 22 / 28 | 600 | Needs you title, attention card titles, repository names, account name |
| Title large | 22 / 28 | 400 | Collapsed top app bar title, the hero's branch |
| Title medium | 16 / 24 | 500 | List item headline (branch, job, project) |
| Title small | 14 / 20 | 500 | Section headers in `primary` |
| Body large / medium | 16/24, 14/20 | 400 | Supporting text |
| Label large / medium | 14/20, 12/16 | 500 | Chips, trailing times and statuses |

Times and durations use tabular figures. The commit hash is the only data shown as is.

## Spacing and shape

4 dp grid. Screen margin 16 dp. Corners: 28 dp for the bold surfaces (hero, attention cards, account card, search bar), 20 dp outer and 4 dp inner for segmented list tiles, 16 dp for the FAB, 12 dp for leading icon squares, 8 dp for chips, full round for buttons, discs and the navigation pill. List tiles: one-line 56 dp, two-line 72 dp, 16 dp padding, 16 dp from leading element to text, 2 dp between tiles. Every control has a 48 dp target.

## Components

| Material 3 component | Where | How in Exact |
| --- | --- | --- |
| Large flexible top app bar | Projects, Activity, Settings | authored (`TopBar` + `Headline` in `material.contract`): `header appearance="none"` with a 64 dp row; the display-small headline is the first thing in the scroller; a scroll-driven animation (`scroll-timeline="--bar"` on the list, `timeline-scope` on the screen) fades the row's title and its scrolled fill (`surfaceContainerHigh`) in between 40 and 104 dp of scroll |
| Medium flexible top app bar | Project, Run details | the same `TopBar` with a Back icon button; trailing overflow on Run details |
| Avatar in the top app bar | Projects | a 32 dp `primary` disc with the account's initial in a 48 dp target; opens Settings |
| Search bar | Projects | authored 56 dp full-round pill in `surfaceContainerHigh` holding a borderless `input type="search"` |
| Filter chips | Projects: All, Needs you, Mine | `FilterChip`: `button aria-pressed`, 32 dp chip in a 48 dp target, check icon when selected |
| Status cards (Gmail, Play Console) | Needs you | authored cards on `surfaceContainerHigh`, 24 dp, a 40 dp `StatusBadge` (the only status colour), title medium, age trailing, Reject (text button) and Deploy or Approve (filled, primary) or Retry (tonal); at most two, the rest behind a *Show N more* text button |
| Basic dialog | Deploy, Approve, Reject | `dialog role="alertdialog"` opened by `showModal("confirm")`: Exact paints Material's `AlertDialog` (headline, supporting text, text buttons *Cancel* and the verb). Words from the domain's `ActionPromptCopy`, computed in `app.ts` as `Run.prompts` |
| Segmented list items | every list | authored tiles: `segTop`/`segBottom` give each tile its corners by position, 2 dp gaps |
| Buttons, button group | hero, cards, connections | native `button` with `buttonStyle` (filled, tinted, plain, outlined): Exact paints Compose's metrics |
| Icon button + dropdown menu | Run details overflow | symbol-only `button` + `popover role="menu"`: Exact paints Material's menu |
| Segmented buttons | Follow, Appearance | `role="radiogroup"` of `role="radio"` buttons: Exact paints `SingleChoiceSegmentedButtonRow` |
| Switch | notification preferences | `input type="checkbox" switch`: Exact paints the M3 switch |
| Extended FAB | Project: Run pipeline | authored 56 dp, 16 dp corners, `secondaryContainer`, level-3 shadow, springy press |
| Modal bottom sheet | Run pipeline | `navigationPresentation="modal" navigationDetent="fit-content"`: Exact paints `ModalBottomSheet` |
| Text fields | Run pipeline | native `input`: Exact paints filled text fields |
| Snackbar | every action | authored (Exact has no snackbar): inverse surface, 4 dp corners, one line at 48 dp, body medium, a close icon, slides up 16 dp and fades, gone after 4 s. No Undo: Deploy, Approve and Reject already ask first and go to the server on confirm; an Undo would have to hold the request back, and a closed app would drop it. |
| Flexible navigation bar | root | authored `tablist appearance="none"`: 64 dp, 56 by 32 dp pill in `secondaryContainer`, filled symbol when selected and outlined when not, label bold when selected |
| Predictive Back, shared axis, fade through | navigation | Exact's own |

## Motion

- Pushes use Exact's shared axis, tab switches its fade through, the sheet slides: all built in.
- The top app bar collapses with the scroll, frame by frame, on the scroll's own clock (scroll-driven animation, no state round trip).
- Attention cards, repository headers and the FAB press with M3 Expressive's spatial spring: in 80 ms ease-out, back over 360 ms on an overshooting curve (`cubic-bezier(0.34, 1.56, 0.64, 1)`). Exact cannot animate a scale under `:active`, so the spring moves the surface 2 dp down instead. Rows keep Material's ripple.
- The snackbar rises 16 dp and fades in over 250 ms (`cubic-bezier(0.2, 0, 0, 1)`).

## Screens

```mermaid
flowchart LR
    SI["Sign in"] --> P["Projects<br/>large bar, avatar<br/>search, chips<br/>Needs you cards<br/>repository groups"]
    P -->|repository tile| PD["Project<br/>medium bar<br/>branches, recent runs<br/>Run pipeline FAB"]
    P -->|branch tile, card| RD["Run details<br/>status hero + actions<br/>pull request, jobs, info<br/>overflow menu"]
    PD --> RD
    PD -->|FAB| RP["Run pipeline<br/>bottom sheet"]
    A["Activity<br/>runs by day"] --> RD
    S["Settings<br/>account, connections<br/>notifications, follow<br/>appearance, sign out"]
```

### Sign in
Centred: an 96 dp tonal rounded square with the rocket symbol, *runsnext* in display small, "Less checking. More context.", one filled *Continue with Google* button, and "Demo workspace. Actions here send nothing."

### Projects
- Large top app bar *Projects* with the account avatar trailing.
- Search bar and the filter chips All, Needs you, Mine.
- **Needs you** (bold): title large emphasized with a count badge, then at most two calm cards (Gmail and Play Console show attention items this way): a 40 dp status badge, the action as the title ("Deploy to sigma", "Approval needed", "Build failed"), "release/2.15 in payments-api" (", superseded" when a newer build exists), the age trailing, then *Reject* and *Deploy* / *Approve*, or *Retry*. More items sit behind *Show 2 more* (then *Show less*), so the first repository group starts in the first viewport.
- *Deploy*, *Approve* and *Reject* ask first in a basic dialog worded by iOS's `ActionPromptCopy`, for example *Deploy release/2.15 to sigma?* / *This approves approve-sigma-deploy for release/2.15 in payments-api.* / *Cancel* / *Deploy*. The confirm button keeps the verb the person tapped, and the snackbar after it says what happened (*Deployed release/2.15 to sigma*). The same dialog guards the hero, the job gate and the iOS-style run controls. Reject's confirm is `destructive=true`, which Exact paints in the error colour.
- **Repositories**: one segmented group per repository (CircleCI and Vercel merged). A chevron on the repository tile folds its branches away (remembered, as in the Mac popover), and at most five branches show, as on iOS, with *Show all N branches* opening the project. The first tile is the repository (provider mark, name in title large emphasized, providers, an aggregate status chip) and opens the project; each branch is a tile with a 40 dp status disc, branch, commit or PR title, age, and a chip row (live environments such as *devnet deploying* or *sigma live*, PR number, author, Vercel preview, auto-approve).
- "Updated 9:41 AM" at the end; an empty filter shows *No branch matches* with *Show all*.

### Project
Medium bar with Back; headline medium name and repository; chips for the aggregate status and providers; *Branches* and *Recent runs* as segmented groups; extended FAB *Run pipeline* (CircleCI projects) opening the Run pipeline sheet (branch, optional environment, *Run pipeline*).

### Run details
- Medium bar with Back; the branch fades into it as the hero scrolls away; overflow menu: Open in CircleCI or Vercel, Open pull request, Copy branch name, Cancel workflow.
- **Status hero** (bold): the status container at 28 dp; a 56 dp status badge, the status in emphasized headline, project and provider, the branch, the duration in emphasized display small ("15m 0s" waiting, "3m 25s" took) beside when it started; then the actions as a button group: *Reject* + *Deploy to sigma* or *Approve*, *Retry*, or *Cancel workflow*.
- Pull request tile, *Workflow jobs* (leading status symbol, job, trailing status; the open gate has its own tonal *Deploy*/*Approve*), *Run information* (workflow and number, environment, author, commit, message, preview).

### Activity
Large bar; runs grouped by day ("Today", "Yesterday") under primary section headers, each a two-line tile: status disc, branch, "Running in web-app", trailing time.

### Settings
Large bar; account card (56 dp avatar, login in title large emphasized); *Connections* with health in words and colour and a tonal *Reconnect*; *Notify me when a run* with switches; *Follow* per project with an All / Mine segmented button and the monitoring mode; *Deploys* (production branches); *Appearance* System / Light / Dark (`setScheme`); *Sign out* as an error-coloured tile.

### Wider windows
Repository groups and attention cards wrap into two columns from about 700 dp (`flex="1 1 340px"`); the navigation bar stays a bar (Exact's navigation rail is not built).

## Exact limitations hit

Each is also recorded with `bun exact.mjs feedback note` (kept local, not sent).

| Gap | What Google does | What this app does |
| --- | --- | --- |
| No medium or large (flexible) top app bar; the projected bar is the 64 dp small one, its colour switches in one frame | Large bar with a headline that collapses into the row on scroll | `header appearance="none"` + scroll-driven animations. Keyframes refuse platform colours (`Canvas`, `-exact-*`), so the scrolled fill is a `surfaceContainer` layer whose opacity animates |
| No segmented (Expressive) list items; grouped lists draw one card | Each item a tile, 2 dp apart, 20/4 dp corners | Authored tiles. A computed multi-value `border-radius` is refused, so each tile writes four computed corner longhands |
| Only the 80 dp baseline navigation bar | 64 dp flexible navigation bar, filled icon when selected | Authored `tablist appearance="none"`. `button appearance` must be a literal, so the tab button is written twice (Material and Apple) |
| `-exact-press-scale` cannot be transitioned; `:active` refuses `scale` | Spring scale and shape morph on press | A translate spring under `:active` |
| `primaryContainer`, `tertiaryContainer`, `errorContainer`, `surfaceBright` are not author-addressable; `color-mix` over a role is refused | Status containers from the scheme | Fixed Material custom palettes in `app.forma`; the FAB uses `secondaryContainer` |
| The switch has no check icon in its thumb | M3 switch shows a check when on | Exact's switch as is |
| No search bar / search view, no navigation rail, no centred title | Search bar opening a search view | An authored search bar holding a plain search field |
| A token named by data is not resolved natively | n/a | Icons chosen by `fn`s with literal arms (`toneIcon`, `tabIcon`) |
| `verify android` sometimes stops one step with "could not drive: the app exited (exit code 70)" (the agent's pipe; the same step passes on the next run) | n/a | Re-checked the step by hand with `agent android "check both"`: no findings |
| Moving the app folder left `app/target` pointing at the old path; `android --run` failed with a rustc dep-info error | n/a | Deleted `app/target` and rebuilt |

Job durations: the wire `BuildJob` carries no timing, so job rows show their status trailing instead of a duration.

`verify android` ends with no findings and nothing accepted in `app.json`. The snackbar floats over the content, as Material's does; the tests wait it out (`clock +4500`) so each end screen is checked without it.

## Critique rounds

Screenshots of every round are in `app/.screens/v2` to `v8` (gitignored); the reference captures of the emulator's own Settings are in `app/.screens/ref`. Scored with Impeccable's critique rubric (Nielsen's ten heuristics, 0 to 4, and the cognitive-load checklist).

| Round | What the screenshots showed | What changed |
| --- | --- | --- |
| 1 (first M3 pass) | Small plain titles, one big rounded card per list with empty oversized rows, flat avatar, generic 80 dp bar, weak hierarchy (the coordinator's review) | Rebuilt on Google's patterns: large flexible top app bar with scroll collapse, segmented list tiles, avatar in the bar, flexible 64 dp navigation bar, Material Symbols Rounded, emphasized type for statuses, names and numbers |
| 2 | Navigation bar double-counted the gesture inset; tiles 16 dp too tall (`min-height` on the content box); attention titles wrapped ("Deploy release/2.15 to sigma"); four big cards pushed repositories off screen; project chips wrapped to two lines; sheet opened full height | Bar left to Exact's inset, `box-sizing="border-box"` on tiles, attention cards say the action ("Deploy to sigma") with "release/2.15 in payments-api" under it, superseded became a meta item, monitoring chip moved to Settings, sheet `fit-content`, overflow menu gained Open in CircleCI and Open pull request |
| 3 | Attention meta wrapped into a column beside the buttons; snackbar stayed across screens in shots | Meta moved under the detail line, buttons on their own row (Reject as a text button, the primary filled in the status accent); shots wait the snackbar out |
| 4 (verify) | 22 fixed sizes, rows that did not wrap at font scale 2.0, the scrolled bar the same colour as the tiles under it | Icons and discs sized in `rem`, repository, connection and follow rows wrap, scrolled bar fill `surfaceContainerHigh` (in dark, `surfaceContainerLow` and the tiles' `surfaceContainer` resolve to the same colour) |
| 5 (focused) | *Needs you* was a wall of four amber cards that pushed the repositories below the fold; Deploy, Approve and Reject fired on one tap | Cards moved to `surfaceContainerHigh` with the status colour only on the badge, at most two shown with *Show N more*; a basic dialog with `ActionPromptCopy` words confirms Deploy, Approve and Reject |

**Projects**, final: visibility of status 4 (status by word, colour and symbol on every row, attention first), match with the real world 4 (Deploy, Approve, Reject, Retry, plain sentences), user control 3 (Cancel in the dialog, but no undo in the snackbar), consistency 4, error prevention 4 (Deploy, Approve and Reject ask first, with the branch and environment named), recognition 4, efficiency 4 (act from the card without opening the run), minimalist 4 (two calm cards, status colour on the badge only), error recovery 3, help 2. Cognitive load: 0 failures (two attention items at once, the rest one tap away).

**Run details**, final: visibility 4 (the hero says the state, how long and what to do), real world 4, control 3, consistency 4, error prevention 3, recognition 4, efficiency 4, minimalist 4, recovery 3, help 2. Cognitive load: 0 failures.

## Still weak, and how to fix it

- **No undo on the snackbar.** Deploy, Approve and Reject now confirm first; an *Undo* action would still help for Retry and Cancel workflow.
- **The switch has no check in its thumb** and **press feedback cannot scale**; both need Exact (noted above).
- **The status colour is gone from the card buttons.** Deploy and Approve are filled `primary` now, so the only amber on a card is its badge; if hold items need to stand apart from failures at a glance, the badge carries it alone.
- **No navigation rail** on wide windows; the cards wrap to two columns but the bar stays at the bottom.
- **Job durations** need a timing field on the wire `BuildJob`.

## Screenshots

`docs/images/android/`: `projects-light.png`, `projects-scrolled-dark.png` (the bar collapsed), `run-hold-light.png`, `run-confirm-light.png` (the Deploy dialog), `run-failed-dark.png`, `settings-light.png`, `activity-dark.png`. Every screen in light and dark is in `app/.screens/` (gitignored), written by `sh app/tools/screens.sh <dir>`; the last round is `app/.screens/v8/`, also copied to `app/.screens/`.
