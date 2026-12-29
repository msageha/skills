# switch2-control コマンド例

そのまま実行できる `curl` の例。ほかの endpoint と request / response の schema は [api-reference.md](api-reference.md) (OpenAPI 文書からの引き方と、文書に無い事実) にある。Base URL: `https://switch2-controller.msageha.net/api`。

例は `set -o pipefail` のもとで、応答を jq に通す要求には `curl -sSf` を、入力 (`/press`・`/stick`・`/macro`) には `curl -sS --fail-with-body` を使う。どちらも接続できないときと HTTP status が 400 以上のときは非ゼロで終わる (未接続か `input_epoch` が今の値と違う `409`、入力の待ちが溢れた `429` を含む)。`-f` は本文を捨てるので、エラーの本文が jq で結果のように整形されない。`--fail-with-body` は本文を出すので、API の `422` ならマクロの誤りの理由 (行番号を含む) が `detail` で読める。`/press`・`/stick`・`/macro` は成功すると `202` で `{"macro_id": ...}` を返す。`<input_epoch>` は送る入力を決めるときに読んだ `/status` の値に置き換える。`429` の後は `/status` の `pending_input_seconds` が 60 以下になるのを待って、同じ body で送り直す。タイムアウトや reverse proxy の `502`・`504` など結果が分からない失敗の後は、送り直す前にユーザーに確かめる (二重入力になりうる)。

## 接続状態

```bash
set -o pipefail
curl -sSf "https://switch2-controller.msageha.net/api/status" | jq '{state, mode, error, switch_address, player, pending_input_seconds, input_epoch, bluetooth}'

# つながらないとき: 再接続の試行の結果と、アダプタのリセットの回数 (API の起動から)
curl -sSf "https://switch2-controller.msageha.net/api/metrics" | grep -E '^switch2_controller_(reconnect_attempts|adapter_resets|adapter_unavailable|crashes)_total'
```

## 再接続

接続の復旧を頼まれたときか、頼まれた入力に要るのに `state` が `connected` でないときに、`mode` が `reconnect` なら送る (`pairing` / `stopped` なら、送る前にユーザーに確かめる)。送ると接続の試みと待ち受けを作り直すので、先に 60 秒ほどおいて `/status` を読み直し、SKILL.md の要点に従って送るかを決める (`reconnecting` の最中や、`switch_bonded` が `false` の `connecting` では送らない)。送った後も 15〜60 秒おいてから `/status` を確かめる。

```bash
set -o pipefail
curl -sSf -X POST "https://switch2-controller.msageha.net/api/reconnect" | jq '{state, mode, error}'
```

## 入力の例について

以下のブロックは例の並びで、まとめて実行すると全部の入力が Switch 2 に送られる。依頼に合う `curl` を 1 コマンドだけ選んで送る (行の継続 `\` で続く行も含めて 1 コマンド)。送る前に `/status` で `state` が `connected` かを確かめて (報告に使う) `input_epoch` を読み、`home` / `HOME` はユーザーが指示したときだけ使う。

## ボタンを押す

```bash
set -o pipefail
# A を既定の秒数だけ押す
curl -sS --fail-with-body -X POST "https://switch2-controller.msageha.net/api/press" -H 'Content-Type: application/json' -d '{"buttons": ["a"], "input_epoch": "<input_epoch>"}'
# L と R を同時に 2 秒押し続ける
curl -sS --fail-with-body -X POST "https://switch2-controller.msageha.net/api/press" -H 'Content-Type: application/json' -d '{"buttons": ["l", "r"], "duration": 2, "input_epoch": "<input_epoch>"}'
# 十字キーの上
curl -sS --fail-with-body -X POST "https://switch2-controller.msageha.net/api/press" -H 'Content-Type: application/json' -d '{"buttons": ["up"], "input_epoch": "<input_epoch>"}'
```

## スティック

```bash
set -o pipefail
# 左スティックを右に既定の秒数だけ倒す
curl -sS --fail-with-body -X POST "https://switch2-controller.msageha.net/api/stick" -H 'Content-Type: application/json' -d '{"stick": "left", "x": 100, "y": 0, "input_epoch": "<input_epoch>"}'
# 右スティックを下に 1.5 秒倒す
curl -sS --fail-with-body -X POST "https://switch2-controller.msageha.net/api/stick" -H 'Content-Type: application/json' -d '{"stick": "right", "x": 0, "y": -100, "duration": 1.5, "input_epoch": "<input_epoch>"}'
```

## マクロ (複数入力のシーケンス)

```bash
set -o pipefail
# 左スティックを右に 1 秒倒し、A と B を同時に押し、0.5 秒待って ZL と ZR を押す
curl -sS --fail-with-body -X POST "https://switch2-controller.msageha.net/api/macro" -H 'Content-Type: application/json' \
  -d '{"macro": "L_STICK@+100+000 1.0s\nA B 0.1s\n0.5s\nZL ZR 0.3s", "input_epoch": "<input_epoch>"}'
# A を 3 回押す (LOOP の続く行は字下げする)
curl -sS --fail-with-body -X POST "https://switch2-controller.msageha.net/api/macro" -H 'Content-Type: application/json' \
  -d '{"macro": "LOOP 3\n  A 0.1s\n  0.3s", "input_epoch": "<input_epoch>"}'
# ZL を押したまま、左スティックを右に倒して A を押す
curl -sS --fail-with-body -X POST "https://switch2-controller.msageha.net/api/macro" -H 'Content-Type: application/json' \
  -d '{"macro": "HOLD ZL\n  L_STICK@+100+000 1.0s\n  A 0.1s", "input_epoch": "<input_epoch>"}'
```

## 実行中と待っている入力を捨てる

実行中の入力も止め、押している入力を離す。ユーザーが止めるよう頼んだときか、捨ててよいと確かめたときだけ送る。接続は保つ。`<input_epoch>` は止める対象を決めたとき (ユーザーに確かめる前) に読んだ値にする。`202` は要求を受け付けたことだけを示し、止める処理は後から進む。`409` と、止めたかが分からないとき (`-m` の期限切れを含む) の扱いは SKILL.md の要点にある。

```bash
set -o pipefail
curl -sSf -m 10 -X POST "https://switch2-controller.msageha.net/api/clear" -H 'Content-Type: application/json' -d '{"input_epoch": "<input_epoch>"}' | jq '{input_epoch}'
```

## 失敗した要求の理由を見る

`-f` を付けた上の例は、失敗した要求の本文を出さない。reverse proxy の `403`・`502`・`504` と API の `400` (`Host` を許可していない) は、どの endpoint でも同じように起きるので、状態を変えない `GET /status` を `-f` なしで送り、status・content type (API は JSON、reverse proxy は `text/html`)・本文を見て見分ける。HTTP の応答が届かなかったときだけ非ゼロで終わる。入力系の `POST` は、送り直すと入力が積まれうるので、この形で送り直さない。

```bash
(
  dir=$(mktemp -d) || exit 1
  trap 'rm -r "$dir"' EXIT
  curl -sS -o "$dir/body" -w '%{http_code} %{content_type}\n' "https://switch2-controller.msageha.net/api/status" || exit 1
  head -c 2000 "$dir/body" && echo
)
```
