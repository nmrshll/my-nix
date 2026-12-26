# Stageshow in SolidJS

Use the [example index](../upstream.md) to choose a composition. Read the
matching scene in [examples](../examples/) and compare it with the target
app. Record its design width, crop, visible rows, cursor targets, sequence
and final state. Adapt the [look](../references/looks.md) to the host's
tokens, icons and typography. Preserve the upstream license and applicable
asset notices when reusing files.

## Build the scene

Keep the target app's Solid renderer, build settings and dependencies.
Leave the upstream React example and playground in the skill. Do not copy
the React barrel, add React or switch JSX runtimes to make an example work.

| Upstream concept | Solid implementation |
| --- | --- |
| Stage and frames | Use a positioned, clipped scene inside the host layout. Match the reference geometry. Recompose at narrow widths when scaling makes text too small. |
| Script and Act | Express the visible state of each beat with signals or a store. Group simultaneous writes with batch. Use the [timeline](timeline.ts) for a finite sequence. |
| Row, Field, Chip and icons | Use the host design system and icon set. Render illustrative controls as inert markup. Use For with stable items for moving rows. |
| Cursor and targets | Anchor to a positioned target for a single move. For multiple targets measure refs after mount and on resize. Convert both rectangles to scene coordinates, accounting for scale. Keep the pointer decorative. |
| Exits and swaps | Keep both states mounted through the transition. Toggle data attributes or classList. Use Show only when unmounting is safe. |

The upstream [measurement](../kit/measure.ts) and [easing](../kit/ease.ts)
helpers can be copied individually. Check imports before reusing other
files. The kit's Act and Stage implementations depend on React.

For a still, render the settled payoff directly. For a short animation,
copy [timeline.ts](timeline.ts) alongside the scene and adapt
[SaveDemo.tsx](SaveDemo.tsx) and [save-demo.css](save-demo.css). These
files demonstrate a single interaction. Use the brief's content and
timing. Keep reactive reads in JSX or accessors. Use onMount for browser
APIs and onCleanup for any extra listeners, frames or observers.

## Check the result

Run the host's typecheck and build. Inspect the actual Solid route in a
browser at the target width and 390px. Check the opening, cursor landing,
state change and final hold against the [review guide](../references/verify.md).
Test reduced motion, initial server output when applicable, resize and
navigation away mid-sequence. Describe meaningful information in accessible
text and hide purely decorative layers from assistive technology.

Use browser screenshots for Solid scenes. The upstream film gates and
state capture rely on Stage instrumentation that this helper does not
provide. Report which checks actually ran.
