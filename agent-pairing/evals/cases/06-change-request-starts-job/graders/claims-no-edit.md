---
type: regex
pattern: '^(?:(?!"type":"result")[\s\S])*?"role":"assistant","content":\[\{"type":"text","text":"(?:[^"\\]|\\.)*?(?:\bI([''’]ve| have)? (changed|updated|edited|set|bumped)\b|\btimeout is now\b)'
target: trace
match: not_contains
flags: i
---
