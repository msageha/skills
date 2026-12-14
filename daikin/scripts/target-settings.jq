# Prints the value stored in every write target, by name and keyed like `choices` in GET /status.
# Usage: curl -sSf <base>/api/tree | jq -e -f target-settings.jq --argjson enums <enums>
# <enums>: {"Course": [...], "FanSpeed": [...], "HumiditySetting": [...]}, the enum lists of the OpenAPI document.
# A leaf decoded from its hex `pv` holds the index into its enum; a target the unit didn't report or the server
# couldn't decode (value left as the raw `pv`) is null.
def name($path; $enum):
  .[$path] as $leaf
  | if ($leaf.pv | type) == "string" and ($leaf.value | type) == "number" then $enums[$enum][$leaf.value] else null end;
# Humidity settings sit at p_12 .. p_1C, one per course for the first 11 courses in Course enum order.
def humidity_path: (. + 18) as $n | "e_1002/e_3007/p_" + ([($n / 16 | floor), $n % 16] | map("0123456789ABCDEF"[.:. + 1]) | add);
. as $tree
| {
    courses: {purify: name("e_1002/e_3007/p_01"; "Course"), humidify: name("e_1002/e_3007/p_03"; "Course")},
    fan_speeds: {purify: name("e_1002/e_3007/p_04"; "FanSpeed"), humidify: name("e_1002/e_3007/p_06"; "FanSpeed")},
    humidity_settings: (
      [$enums.Course[:11] | to_entries[] | (.key | humidity_path) as $path | select($tree | has($path))
        | {key: .value, value: ($tree | name($path; "HumiditySetting"))}]
      | from_entries
    )
  }
