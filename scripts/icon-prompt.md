# App icon

- `icon-artwork-source.png` was generated with `google/gemini-3-pro-image` via OpenRouter on 2026-12-02 (one of four candidates, two Gemini and two GPT-5.4 Image). Purple redesign; replaces the tomato icon of 2026-11-25.
- `mask-icon.py` crops it (keeps 100%) and masks it into the macOS icon grid (824 px tile, radius 185, in a 1024 canvas, soft shadow):
  `python3 scripts/mask-icon.py scripts/icon-artwork-source.png Resources/AppIcon-1024.png 1.0`
- `build.sh` turns `Resources/AppIcon-1024.png` into `AppIcon.icns` with `sips` + `iconutil`.

## Prompt

Square app icon artwork for a macOS focus timer app. 1024x1024, full-bleed square canvas: the background must fill the entire square edge to edge; do NOT draw rounded corners, a border, a tile, a shadow around the tile, or a device frame (I will mask it myself). Subject, centred, about 66% of the canvas: a single circular timer dial made of dark smoked glass with real depth. Around it, a thick luminous progress ring with rounded ends, a smooth gradient from bright violet (#A78BFA) at its leading end to deep indigo (#4F46E5) at its tail, showing about 70% of the time remaining: it starts at 12 o'clock and runs clockwise, leaving a dim track for the rest. The leading end of the ring has a slightly raised round cap casting a soft shadow onto the ring, like Apple Watch activity rings. A soft violet bloom glows behind the ring. Background: smooth deep twilight gradient, dark indigo-violet (#1E1B4B) at the bottom to violet (#4C1D95) at the top-left, very subtle. Style: premium Apple macOS Sequoia app icon, soft studio light from the top-left, a gentle specular highlight on the glass, clean, minimal, no clutter, no tick marks, no hands, no play symbol. Absolutely no text, letters, numbers or watermark.
