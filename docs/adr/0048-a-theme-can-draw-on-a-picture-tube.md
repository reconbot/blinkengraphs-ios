# 48. A Theme can draw on a picture tube

**Status:** accepted; it draws the spec Style token `crt`, which the desktop apps ignore.

The owner asked for a CRT's glow and distortion on iPhone and Apple TV, and then for a Theme of its own, CRT, beside a flat Hacker. `crt` is how strongly it shows, 0 to 1, so a user's own Theme can have it too.

- **Two shaders** (`CRT.metal`). `crtTube` bends a view and pulls its red and blue apart. `crtGlass` lies over the whole window with the scanlines, the dimmer edge and the round corners.
- **Views are bent one at a time**, all by one field in screen coordinates, so they line up as one curved picture. Apple says a [`layerEffect`](https://developer.apple.com/documentation/swiftui/view/layereffect(_:maxsampleoffset:isenabled:)) may draw a placeholder in place of a UIKit view, so the text field while in use, the view picker, Advanced and all of Settings stay flat under the glass. The Domain, Email and Services cards do too: Email holds a text field and a web view, and on a phone the bend is too slight to miss.
- **A phone bows only a few points**, since the shader moves the picture and not where a tap lands. Apple TV has focus instead of taps, and bows about five times as far.
- **The bloom is the Theme's own glow, spread wider.** A bloom of a few samples in the shader showed as ghost copies of the text.
- **The screen is measured before `ignoresSafeArea()`**. Outside it, the size comes back without the safe areas and the glass stops short.
- **Scanlines are wide enough to see one by one**: 3 points on a phone, 5 on Apple TV, with a gap that takes 42% of the light. The first ones (2 and 4 points, about 20%) read as a faint haze. What they borrow, with none of the code: [cool-retro-term](https://github.com/Swordfish90/cool-retro-term) brightens a line's middle as well as darkening its gap, and lights the empty screen; its code is GPL and this repo is MIT. [Timothy Lottes' public-domain shader](https://github.com/libretro/glsl-shaders/blob/master/crt/shaders/crt-lottes.glsl) gives the line a Gaussian beam. [Windows Terminal's](https://github.com/microsoft/terminal/blob/main/src/renderer/atlas/custom_shader_ps.hlsl) square wave halves every other row, which shimmers once the screen is bent.
- **A soft band of light rolls down it at random**, one 5-second pass every 3 to 12 seconds, like cool-retro-term's glowing line. It replaces thin bright lines that flickered and looked like dashed rules drawn on the page. It is a view of its own under the glass, so the glass isn't redrawn and nothing runs between passes. Reduce Motion turns it off. Screenshots hold one still.
- **Not measured:** the frame rate on a real Apple TV.
