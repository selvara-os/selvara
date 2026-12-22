---
title: A guide whose step no longer matches the UI
category: test
keywords: harness, failing step
settings_page: kcm_{id}_appearance
---
# Deliberate failure

The second step names a button that does not exist: the harness must stop
this guide, name the step and exit with status 1.

```steps
open kcm_{id}_appearance
expect "Accent color"
click "Rainbow"
screenshot never-reached
```
