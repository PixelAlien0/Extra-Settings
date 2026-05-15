**Recent Changelog**
**Full-Screen UI**: Added a dedicated full-screen mode that dynamically expands into multiple columns (up to 4) depending on your screen resolution.
**Top Bar Integration**: The GUI now accurately calculates the game's Top Bar position and scales perfectly underneath it without overlapping.
**Input Blocking**: Clicking or scrolling inside the full-screen menu no longer accidentally interacts with the game world (no accidental zooming or unit selection).
**UI Polish**: Added a dark, frosted background blur when in full-screen mode to make settings easier to read.
**Custom Ground Textures**: Added a massive new system to load PBR ground textures (Diffuse, Normal, AO, Roughness, Displacement) directly from the LuaUI/Images/ground/ folder.
**Volumetric 3D Grass**: Included highly-optimized 3D grass/kelp generation that accurately bends around your units using localized bounding spheres.
All Included Effects Breakdown

**Skybox & Lighting**

**Custom Skyboxes**: Load panoramic or cubemap images directly from a folder.
**Projection Type & Flip**: Change how the skybox wraps around the world and mirror it horizontally.
**Adaptive Light**: Automatically analyzes the skybox colors and tints the entire map's lighting to match.
**Day/Night Cycle**: Fully animates the sun moving across the sky, dynamically casting shifting shadows and changing colors based on the time of day.

**Environment & Custom Ground**

**Custom Ground Textures**: Overwrite the map's terrain with your own textures, complete with 3D Parallax Displacement, Normals, and Roughness mapping.
**Ground Blend Mode**: Choose how the custom ground mixes with the original map (Replace, Multiply, Screen, Overlay, Soft Light).
**3D Grass Presets**: Adds volumetric grass, wheat, or alien kelp that physically bends out of the way when units walk over it.
**Water & Shadow Tint**: Apply deep abyssal, toxic, or blood tints to water, and shift map shadows to cold blue, purple, or red.
**Map Edge Skirt**: Hide the ugly void at the edges of the map with a solid color block.
**Dynamic FOV**: Automatically widens the camera lens as you zoom out for a more cinematic view.
**Depth Fog & Biomes**: Add thick atmospheric height-fog or completely re-color the map's terrain to winter, martian, or corrupted themes.

**Color & Tone**

**Cinematic Profiles**: Quick color grading presets (The Matrix, Mars, Noir, Overwatch).
**Color Correction**: Master controls for Brightness, Contrast, Vibrance, Saturation, Gamma, Shadow Lift, and Color Temperature.
**Color Blindness Modes**: Simulates or corrects for Protanopia, Deuteranopia, and Tritanopia.
**Sin City (Color Splash)**: Turn the game black and white, leaving only Red, Blue, or Green visible.
**Tonemapping** & Depth: Choose between Linear, Reinhard, ACES, or Filmic tonemapping curves, or reduce the color depth down to 8-Bit or Gameboy palettes.
**Stylization**: Invert colors, apply comic-book Cel Shading, or blast the screen with Neon Overdrive.

**Lens & Distortion**

**Analog Distortion**: Apply VHS tape wobble, heavy Vignettes, or RGB Chroma Shift at the edges of the screen.
**Lens Warping**: Fisheye/Pincushion distortion, CRT monitor screen bulging, and true GoPro spherical lenses.
**Camera Effects**: Simulate dirty camera lenses, blazing heat haze near the ground, frosty frozen edges, or Anime-style speedlines.
**Tilt-Shift**: Fake a "miniature toy" effect by heavily blurring the top and bottom of the screen.

**Blur & Bloom**

**Atmospheric Perspective**: Washes out distant terrain and units in thick atmospheric fog.
**Bloom & Glow**: High-quality core bloom, and tight integration with BAR's deferred unit bloom engine.
**Wet Puddles (SSR)**: True Screen-Space Reflections. Creates dynamic water puddles that reflect units and the sky.
**Light Dynamics**: Fake Global Illumination (bounces light onto the terrain), Anamorphic lens flares (JJ Abrams blue streaks), and screen-space Godrays.
**Sharpness & Shading**: Contrast Adaptive Sharpening (CAS), Detail Clarity boosting, and Faux Ambient Occlusion to darken crevices.

**Film & Retro**

**Cinematic Noise**: Film grain, CRT Phosphor glow, and CRT Scanlines.
**Retro Rendering**: Pixelate the screen, apply Bayer Dithering to eliminate banding, or use a Comic-book Halftone dot matrix print style.
**Tactical Filters**: Thermal Infrared heat vision, Splinter Cell-style Night Vision goggles, and Digital Glitch datamoshing.
**Macintosh 1984**: Ultra-strict 1-bit rendering (pure black and white pixels only).

**Layers & Blending Engine**

**Layers**: 4 independent layers allowing you to overlay solid colors or custom gradient files.
**Blend Modes**: Multiply, Screen, Overlay, Soft Light, and Hard Light.
**Layer Shapes**: Apply gradients globally, or restrict them to Radial or Vignette masks.
**Target Masking**: Apply Blur, Film, or Color effects exclusively to specific parts of the game (e.g., Blur only the Sky, or Color Grade only the Terrain).
**Effect Order**: Swap the rendering pipeline to draw Film Grain before Blur, or vice versa, for vastly different visual styles.
