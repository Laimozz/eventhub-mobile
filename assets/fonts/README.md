# Local typography

Unmodified variable TTFs and SIL Open Font License 1.1 files downloaded from
https://github.com/google/fonts/tree/06bfe0d62a98375cb09c942fa18e68bd32cff057/ofl
on 2026-11-23. No runtime font download or extra dependency.

- `plusjakartasans/PlusJakartaSans[wght].ttf` → `PlusJakartaSans.ttf`;
  SHA256 `89b3fb38aa0d275d7a731d0d817a4f1622b316b4d7fbdecf02ee9099ff68bc8`.
- `inter/Inter[opsz,wght].ttf` → `Inter.ttf`;
  SHA256 `29160a80ff49ddcab2c97711247e08b1fab27a484a329ce8b813d820dc559031`.
- Each accompanying `*-OFL.txt` is the upstream license, retained verbatim.

Families come from AUTH01 HTML font links and vibrant_pulse_ticketing/DESIGN.md.
AppTextStyles sets the variable weight axes explicitly. Goldens load the same
bundled font bytes via FontLoader; serif fallback in several Stitch exports is
not reproduced. Flutter Material icons approximate Material Symbols Outlined.
