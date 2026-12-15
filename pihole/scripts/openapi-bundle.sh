#!/usr/bin/env bash
# Prints the Pi-hole API's OpenAPI document as one JSON document whose $refs are all local,
# so that jq can read it: pipe it into openapi-operation.jq (in this directory) to get one
# operation, or into a jq filter over `.paths` to list them.
# Usage: openapi-bundle.sh
# Pi-hole serves the document as YAML files that refer to each other
# (main.yaml: `$ref: 'stats.yaml#/components/paths/summary'`). Each file goes under
# `x-files.<file name>` in the output, every $ref is rewritten to point there, and each
# `paths` entry, a $ref to a path item in another file, is replaced with that path item.
# Needs curl, jq and mikefarah's yq 4.47.1 or later (--yaml-fix-merge-anchor-to-spec applies
# domains.yaml's `<<:` merge keys as YAML specifies: the keys written beside them win).
# The Python yq takes other arguments.
set -euo pipefail

base=https://pihole.msageha.net/api/docs/specs
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT

queue=(main.yaml)
while ((${#queue[@]})); do
  name=${queue[0]}
  queue=("${queue[@]:1}")
  [[ ! -e $dir/$name ]] || continue
  curl -sSf -m 30 "$base/$name" | yq --yaml-fix-merge-anchor-to-spec -o=json 'explode(.)' >"$dir/$name"
  while IFS= read -r ref; do
    # A file name from a $ref goes into the URL: allow only a plain file name in the same directory.
    if [[ ! $ref =~ ^[A-Za-z0-9_-]+\.yaml$ ]]; then
      echo "unexpected file in a \$ref of $name: $ref" >&2
      exit 1
    fi
    queue+=("$ref")
  done < <(jq -r '[.. | objects | ."$ref"? | strings | split("#")[0] | select(. != "")] | unique[]' "$dir/$name")
done

# Each file is read with input_filename, so the arguments are the bare file names.
cd "$dir"
jq -n '
  # A $ref "<file>#<pointer>" (or "#<pointer>" inside <file>, or "<file>" for its root)
  # becomes "#/x-files/<file><pointer>".
  def localize($file):
    walk(if type == "object" and (."$ref" | type) == "string" then
      ."$ref" |= (split("#") as [$f, $p] | "#/x-files/\(if $f == "" then $file else $f end)\($p // "")")
    else . end);
  def pointer: ltrimstr("#/") | split("/") | map(gsub("~1"; "/") | gsub("~0"; "~"));
  (reduce inputs as $doc ({}; . + {(input_filename): ($doc | localize(input_filename))})) as $files
  | {"x-files": $files} as $root
  | $files["main.yaml"]
  # A path item that is a $ref (possibly to another $ref) is replaced with the path item it
  # refers to, plus the fields written beside the $ref, since openapi-operation.jq reads the
  # operations of a path item directly.
  | def deref($seen):
      if has("$ref") then
        ."$ref" as $ref
        | if $ref | IN($seen[]) then error("circular path item \($ref)") else . end
        | ($root | getpath($ref | pointer) // error("unresolvable path item \($ref)") | deref($seen + [$ref]))
          + del(."$ref")
      else . end;
    .paths |= with_entries(if .key | startswith("/") then .value |= deref([]) else . end)
  | . + $root
' -- *.yaml
