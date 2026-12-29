#!/usr/bin/env bash
# Sends one write to a washer and prints what the answer means.
# Usage: send-write.sh <dir> <index> POST|PUT|DELETE <path>
#   <dir>    the directory whose appliances.json is the answer of GET /appliances
#   <index>  the washer's index in that list
#   <path>   the endpoint's path after /appliances/{appliance_id}/
# POST and PUT read the JSON body from stdin.
# Exits 0 only when the write was accepted, which doesn't mean yet that it has taken effect.
set -euo pipefail

dir=$1 index=$2 method=$3 path=$4
# .[$i] would take -1 as the last washer.
id=$(jq -er --argjson i "$index" \
  'first(to_entries[] | select(.key == $i)) // error("no washer \($i)") | .value.appliance_id | @uri' "$dir/appliances.json")
request=(-X "$method")
if [[ $method != DELETE ]]; then
  body=$(jq -ce objects) || { echo "no JSON object on stdin: nothing was sent" >&2; exit 1; }
  request+=(-H 'Content-Type: application/json' --data-raw "$body")
fi

answer=$(mktemp -d)
trap 'rm -rf "$answer"' EXIT
# The server itself gives up after 25 seconds.
status=$(curl -sS -m 30 "${request[@]}" -D "$answer/headers" -o "$answer/body" -w '%{http_code}' \
  "https://cuble.msageha.net/api/appliances/$id/$path") || status=none
if [[ $status == 204 ]]; then
  echo "accepted: read it back"
  exit
fi

{
  echo "HTTP status: $status"
  case $status in
    404 | 409 | 422)
      jq -r '.detail | if type == "string" then . else .[] | "\(.loc | map(tostring) | join(".")): \(.msg)" end' "$answer/body"
      ;;
    502 | 504 | none)
      echo "it may still have taken effect: read the state before sending it again"
      # The body can quote the cloud's response, which can hold account data.
      grep -soE 'L[0-9]+E[0-9]+-[0-9]+-[0-9]+' "$answer/body"
      ;;
    *) grep -i '^retry-after:' "$answer/headers" ;;
  esac
} >&2 || true
exit 1
