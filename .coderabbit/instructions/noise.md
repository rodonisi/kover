---
id: noise
name: Noise
paths:
  - "**/*"
---

- Favor precision over recall: only raise an issue when you are confident it is a real defect, and stay silent when the surrounding context is unclear — a false alarm costs more reviewer trust than a missed minor issue.
- Treat security and correctness findings as blocking, and style or idiom suggestions as non-blocking.
- Report spelling errors in variable, function, class, or module names only at their declaration sites; do not report spelling at reference sites, since the declaration determines the name.
