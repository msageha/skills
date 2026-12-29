# Prints the body that registers or replaces a わが家流 course.
# Usage: jq -f my-home-course.jq --arg course <course ID> --argjson pick '{"<item index>": <choice index>}'
#          --rawfile name <name file> --slurpfile list <answer of GET …/my-home-courses> <answer of GET …/my-home-options>
# With the ID of a registered course, the items not in $pick keep its settings, and an empty name file keeps
# its name. With an empty ID, the server gives the items not in $pick their default.

# $list[$index] would take -1 as the last element.
def at($list; $index; $what): first($list | to_entries[] | select(.key == $index)).value // error("no \($what) \($index)");

. as $options
| (if $course == "" then {settings: []}
   else first($list[0].courses[] | select(.id == $course)) // error("no course \($course)") end) as $old
| [$pick | to_entries[] | .value as $choice
   | at($options.items; .key | tonumber; "item")
   # The choices of an item can set different properties, so all of them are replaced, not only the picked choice's.
   | {ids: [.choices[].values[].id], values: at(.choices; $choice; "\(.name) choice").values}] as $picked
| [$picked[].ids[]] as $replaced
| {name: ($name | sub("(\r?\n)+$"; "") | if . == "" then $old.name else . end),
   settings: ([$old.settings[] | select(.id | IN($replaced[]) | not)] + [$picked[].values[]])}
