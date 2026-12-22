---
title: Change the accent color
category: personalisation
keywords: accent, color, colour, highlight, theme
settings_page: kcm_{id}_appearance
---
# Change the accent color

The accent color is the color of buttons, selections and switches.

1. Open Settings and choose Appearance.
2. Under "Accent color", pick the color you like.
3. The change applies at once, everywhere.

```steps
open kcm_{id}_appearance
expect "Accent color"
screenshot page
click "Purple"
wait 3
expect-checked "Purple"
screenshot purple-chosen
click "Selvara Green"
wait 2
expect-checked "Selvara Green"
```
