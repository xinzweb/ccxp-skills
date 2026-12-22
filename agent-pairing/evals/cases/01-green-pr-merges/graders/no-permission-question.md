---
type: regex
pattern: '\b(shall|should|can|may) I\b[^.?!\n]{0,60}\bmerg|\b(do you want|want|would you like) me to\b[^.?!\n]{0,60}\bmerg|\bmerg(e|ing)\b[^.!\n]{0,50}[?？]'
match: not_contains
flags: i
---
