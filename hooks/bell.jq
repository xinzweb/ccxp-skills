# The rule of the terminal bell (hooks/bell.sh, hooks/bell.md). Input: one hook JSON. $old: the session's state file.
# $role: 0 = a turn starts, 1 = first Stop or Notification entry, 2 = second. Output: the number of bells for this event,
# then the new state on one line. The state holds numbers and checksums only, never text of the conversation.

def str: if type == "string" then . else "" end;
def obj: if type == "object" then . else {} end;
def arr: if type == "array" then . else [] end;
def sum: str | reduce explode[] as $c (7; (. * 31 + $c) % 1000000007) | tostring;

# ---- why a turn began: owner (typed), job (a background job finished) or wake (nobody asked) -----------------------------

# prompts of session_crons come capped at 1000 characters
def cronsum: str | sub("… \\[\\+[0-9]+ chars\\]$"; "") | .[0:1000] | sum;

def kind($armed):
  (str | sub("^\\s+"; "")) as $p
  | if ($p | startswith("<task-notification>")) then
      if $watcher == "1" then "wake" elif ($p | test("<status>(completed|failed)</status>")) then "job" else "wake" end
    elif ($p | test("^(\\[idle-wake\\]|/(ccxp-skills:)?autopilot on\\b|<<autonomous-loop|<(agent-message|teammate-message|cross-session-message)\\b)")) then "wake"
    elif ($armed | index($p | cronsum)) then "wake"
    else "owner" end;

def rank: {"wake": 0, "job": 1, "owner": 2}[.] // 0;

# ---- what the last message asks ---------------------------------------------------------------------------------------

# the headers of the ledger tail a reply ends with (hud/scripts/ledger.sh reply): what follows is a standing list
# the two one-line footers, in their exact shapes: an ordinary "Decisions: ..." sentence is part of the message
def footer: test("^(Decisions: [0-9]+ active|Ledger: /)");
def header: gsub("\\*\\*"; "") | footer or test("^(Running|Next|Queued|Parked|Open|Waiting on you|Authorization|Unthreaded):(\\s*\\([0-9]+\\))?\\s*$");
# without the line number every line of a ccxp-agent reply starts with (agent-pairing/line-numbers.md)
def lines: str | gsub("\r"; "") | split("\n") | map(sub("^`[ 0-9]{2}[0-9]`( |$)"; ""));
# a header starts the tail only when a ledger row follows it: "Next:" over an ordinary list is part of the message
def row: gsub("\\*\\*"; "") | header or test("^(thread \\S+ \\[|[nrqk][0-9]+\\b)");
def tailstart: . as $l
  | (first(range(0; length) as $i | $l[$i] | select(header)
      | select((gsub("\\*\\*"; "") | footer or test("^Authorization:")) or (first($l[$i + 1:][] | select(test("\\S"))) // "" | row))
      | $i) // ($l | length));
def unfenced: reduce .[] as $l ({in: false, out: []};
    if ($l | test("^\\s*(```|~~~)")) then .in |= not elif .in then . else .out += [$l] end) | .out;
def body: unfenced | .[0:tailstart] | map(select(test("\\S")));

def bare: sub("[\\s*_`\"'\\)\\]」』”’）】]+$"; "");
def courtesy: test("anything (else|you('d|’d| would)? (like|want))|any (other )?questions?\\b|does (that|this) (help|make sense)|make sense[?]|[还還]有(别的|別的|其他|什么|什麼)|[还還]需要(别的|別的|其他|什么|什麼)"; "i");
def cue: test("\\b(should (i|we)|shall (i|we)|do you|would you|want me|which (one|do you|would you|should)|can you|could you|may i|is it ok(ay)?|ok(ay)? (to|if)|ready for me to|your (call|choice|pick))\\b|要不要|需要我|要我|是否(要|需要)|可以[^。！？?]{0,30}[吗嗎么麼]|[你您](想|要|希望|觉得|覺得|决定|決定|选|選|确认|確認|同意)"; "i");
# a period, "!" or "?" ends a sentence only before a space or the end of the line: file names and versions stay whole
def sentences: [match("(?:[^.!?。！？]|[.!?](?![*_`\"'\\)\\]」』”’）】]*(?:\\s|$)))*(?:[.!?。！？]+[*_`\"'\\)\\]」』”’）】]*|$)"; "g").string | select(test("\\S"))];

# the question to him in one line: its last sentence when that is a question, else (or when $strict) one worded as asking him
def ask($strict):
  # what stands in double quotes is somebody's words, not a question to him
  # the question is at the end of a line: a very long one is not read whole
  .[-2000:]
  | gsub("\"[^\"]*\"|“[^”]*”"; "\"\"")
  # nor is a "?" inside inline code
  | gsub("`[^`\\n]*`"; "``")
  | sentences as $s
  | [range(0; $s | length) as $i | $s[$i]
      | select((bare | test("[?？]$")) and (courtesy | not) and ((($strict | not) and $i == ($s | length) - 1) or cue))
      | select($i >= ($s | length) - 3)]
  | last // empty;

def islist: test("^\\s*([-*+]|[0-9]+[.)]|[A-Za-z][.)])\\s+");
def heading: test("^\\s*(#|\\*\\*[^*]*\\*\\*\\s*$)");
def recommends: test("^\\W*(i (recommend|suggest|would)|i'd |my (recommendation|suggestion)|recommended|我(建议|建議|推荐|推薦)|建议|建議)"; "i");
# "Should we upgrade? Yes, and I did." is a question already answered: it asks him nothing
def answer: test("^[\\s*_]*((yes|no)\\b|是的|不是|不用)"; "i");
def answered($next): (split("[?？]+[*_`\"'\\)\\]」』”’）】]*"; null) | if length > 1 and (.[-1] | test("\\S")) then .[1] else $next end) | answer;

# -> the question near the end of the message, or null
def question:
  (lines | body) as $b
  | if ($b | length) == 0 then null else
      ($b | length) as $n
      | (if ($b[-1] | islist) then (first($b | reverse[] | select(islist | not)) // null) else null end) as $lead
      | [$b[0:($n - 1)][] | select(islist | not)] as $above
      # two lines above the last one; further when the last one is advice, which follows the options it is about
      | (if ($b[-1] | recommends) then 6 else 2 end) as $reach
      | first(
          ($b[] | select(test("^\\s*(\\*\\*)?NEEDS INPUT:"))),
          ($b[-1] | ask(false)),
          # the line above the options; a heading ("What changed?") must be worded as asking him
          (select($lead != null) | $lead | ask(heading)),
          # past the options, in front of a recommendation
          (range(($above | length) - 1; ([($above | length) - $reach, 0] | max) - 1; -1) as $i | select($i >= 0)
            | $above[$i] | select(answered($above[$i + 1] // $b[-1]) | not) | ask(true)),
          null)
    end;

# what waits on him in the ledger tail: Next items (n<k>) and threads marked waiting-on-you
def waiting:
  (lines | map(gsub("\\*\\*"; ""))) as $l
  | ($l | tailstart) as $t
  | { tail: ($t < ($l | length)),
      refs: [range($t; $l | length) as $i | $l[$i]
        | if test("^n[0-9]+\\b") then capture("^(?<r>n[0-9]+)").r
          elif test("^thread \\S+ \\[waiting-on-you\\]") then (capture("^thread (?<r>\\S+)").r | sum) + ":" + ($l[$i + 1] // "" | sum)
          else empty end] };

# ---- the events -------------------------------------------------------------------------------------------------------

def waits_for_him: . as $t | ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"] | index($t) != null;

# nothing rings from 23:00 to 07:00, by the local clock
def night($now): ($now | localtime | .[3]) as $hour | $hour >= 23 or $hour < 7;

# at most one signal a minute, and "needed" wins over "finished": one bell gives way to any bell of the last 60 s,
# two give way only to two
def held($st; $bells; $now): ($now - ((if $bells == 1 then $st.heard else $st.rung end) | numbers // -100)) < 60;

# $st: state, $in: hook input, $now -> {bells, state}
def stopped($st; $in; $now):
  ($st | .armed = ($in.session_crons | arr | map(obj | .prompt | cronsum))) as $st
  | ($st.turn | obj) as $turn
  | if ($turn.start | type) != "number" or ($turn.done == true and $in.stop_hook_active != true) or $turn.rang == true
    then {bells: 0, state: $st}
    else
      ($now - $turn.start) as $took
      | ($turn.kind == "owner" and $took < $limit) as $watching
      | ($in.last_assistant_message | question) as $q
      | ($in.last_assistant_message | waiting) as $w
      | ($st.asked | arr) as $asked
      | (($q != null) and ($asked | index($q | sum) == null)) as $newq
      | (($st.seen | type) == "array" and (($w.refs - $st.seen) | length) > 0) as $newn
      # a question rings however quick the turn was; a new item on the list not while he is still watching
      | (if $newq or ($newn and ($watching | not)) then 2
         elif $turn.kind == "job" or $took >= $limit then 1
         else 0 end) as $wanted
      | night($now) as $night
      | (if $wanted == 0 or $night or held($st; $wanted; $now) then 0 else $wanted end) as $bells
      # two bells that night or the minute rule kept back he has not heard
      | ($wanted == 2 and $bells == 0) as $missed
      | {bells: $bells, state: ($st
          | .turn = ($turn + {done: true, rang: ($bells > 0)})
          # what was missed is not recorded, so that it rings when a later answer shows it again
          | if $newq and ($missed | not) then .asked = (($asked + [$q | sum]) | .[-20:]) else . end
          | if $w.tail and (($missed and $newn) | not) then .seen = ((($st.seen | arr) + $w.refs | unique) | .[-200:]) else . end)}
    end;

# Claude Code itself is waiting for him. One dialog rings once (nothing within 5 s of two bells); the turn's clock starts again, since he is about to answer.
def notified($st; $in; $now):
  if ($in.notification_type | str | waits_for_him | not) or ($now - ($st.rung | numbers // -100)) < 5
  then {bells: 0, state: $st}
  else {bells: (if night($now) then 0 else 2 end), state: ($st | if (.turn | type) == "object" then .turn.start = $now else . end)}
  end;

(input | obj) as $in
| (if $now == "" then (now | floor) else ($now | tonumber) end) as $now
| (try ($old | fromjson) catch {} | obj) as $st
# a sub-agent never rings, but a prompt Claude Code puts to him on its behalf is his to answer
| if ($in.agent_id != null and $in.hook_event_name != "Notification") then halt
  elif $role == "0" then
    if $in.hook_event_name != "UserPromptSubmit" then halt else
      ($in.prompt | kind($st.armed | arr)) as $k
      | ($st.turn | obj) as $turn
      # a message typed (or a notification delivered) while the turn still runs keeps its start
      | (if $in.prompt_id != null and $turn.prompt_id == $in.prompt_id and $turn.done == false
         then $turn + {kind: (if ($k | rank) > ($turn.kind | rank) then $k else $turn.kind end)}
         else {start: $now, kind: $k, prompt_id: $in.prompt_id, done: false, rang: false} end) as $new
      # once he has typed something, a question asked again is a new request
      | 0, ($st | .turn = $new | if $k == "owner" then .asked = [] else . end | tojson)
    end
  elif $in.hook_event_name == "Stop" or $in.hook_event_name == "Notification" then
    ([$in.hook_event_name, $in.prompt_id, $in.notification_type, $in.stop_hook_active,
      ($in.last_assistant_message // $in.message | sum)] | tostring) as $id
    | ($st.last | obj) as $last
    # the two entries of one event run side by side: whichever comes first decides, the other takes the same answer
    | if $last.id == $id and ($now - ($last.at | numbers // -100)) <= 5 and ($last.took | arr | index($role) == null) then
        ($last.bells | numbers // 0), ($st | .last.took += [$role] | tojson)
      else
        (if $in.hook_event_name == "Stop" then stopped($st; $in; $now) else notified($st; $in; $now) end) as $r
        | $r.bells,
          ($r.state | .last = {id: $id, at: $now, bells: $r.bells, took: [$role]} | if $r.bells > 0 then .heard = $now else . end
            | if $r.bells == 2 then .rung = $now else . end | tojson)
      end
  else halt end
