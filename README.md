# Chromatic

Drag to make bricks, tilt to pour them. Every collision plays the next note of a
twelve-tone row, and the brick takes that note's color. A rebuild of ChromaBricks (2011),
using its original sound samples.

No build step. Run locally with `python3 -m http.server 8000 -d docs`, then open http://localhost:8000.
Phone tilt needs HTTPS and does not work inside most iframes.

Keys: arrows turn gravity, D draw, Z undo line, Delete clear, R rain, E enhanced sound, S shake, ? shortcut list.
Physics: matter.js 0.20.0 (MIT).

Run `./stamp.sh` before committing changes in `docs/`; it versions the asset links so
browsers do not mix cached and new files.

## Apple TV

`tv/` is a native version (SpriteKit, tvOS 17+) with the same settings, colors and samples; it reads
the sounds from `docs/sounds`. Open `tv/Chromatic.xcodeproj` and run. The project file is generated:
edit `tv/project.yml`, then run `xcodegen` in `tv/`. `tv/scripts/make_art.py` redraws the icons.

Remote: swipe moves the pointer, hold and swipe makes bricks, the ring's edges turn gravity (the first
Siri Remote tilts and shakes instead), Play/Pause opens the menu, holding it clears. Keyboard keys match the web.
Debug builds accept `-selftest rain|plain|left|right|draw|clear`, which plays a scene and logs sound and speed.
