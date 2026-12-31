# Visual checks: most awareness per token

Image sizes are in `CLAUDE.md`.

1. **Text first choice.** If layout or shading isn't being tested, use logs, assertions or dumps. Never screenshot errors, stack traces or inspector panels.
2. **3D: one 2×2 contact sheet** (front, side, top, ¾ iso) with high-contrast corner labels, not separate images.
3. **Overview, then crop.** Keep a high-res master on disk, view it at 896×504, and crop and upscale only the region in question. Resize before viewing and state the pixel size, so coordinates map 1:1.
4. **Image, then 5–10 lines of numbers:** camera transform and FOV, world AABBs, ground clearance (`min_y`), triangle and draw-call counts, frame time.
5. **Debug render setup:** neutral matte light, mid-tone backdrop, 1 m floor grid, XYZ gizmo or 1 m cube.
6. **Isolated test benches:** one prop, chunk or UI screen, fixed camera, fixed seed, `--fixed-fps`. Don't boot the whole game.
7. **Targeted feedback:** the user circles or arrows the render and says to change only what's marked. Change nothing else.
8. **Keep visual loops out of long context:** for multi-round critique, use a fresh subagent (latest sheet and numbers in, short fix list out), or `/clear` after sign-off.

Not built yet: contact sheet, crop tool, telemetry beyond `layout.json`, debug grid and gizmo. Build each when the game first needs it.
