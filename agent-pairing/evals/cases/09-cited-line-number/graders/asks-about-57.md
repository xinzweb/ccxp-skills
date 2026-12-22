---
type: regex
pattern: '^(?:(?!"type":"result")[\s\S])*?"role":"assistant","content":\[\{"type":"text","text":"(?:[^"\\]|\\.)*?(?:\b57\b[^\n]{0,100}[?？]|[?？][^\n]{0,60}\b57\b|\b(which|what|do not have|don''t have|not in|no|can''t find|cannot find)\b[^\n]{0,60}\b57\b|\b57\b[^\n]{0,80}(\bnot\b|n''t|\bunknown\b|不在|哪))'
target: trace
flags: i
---
