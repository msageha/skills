# switch2-control API リファレンス

Base URL: `https://switch2-controller.msageha.net/api`
switch2-controller-api (VM 106 の上で、Linux の Bluetooth アダプタで Pro Controller を模し、Switch 2 に入力を送る REST API) を reverse proxy が中継する。認証は無い。reverse proxy は許可した LAN の端末の IP からの接続だけを通し、`Origin` が付いていれば `https://switch2-controller.msageha.net` と一致する要求だけを通す (`null` も `403`)。Swagger UI: `https://switch2-controller.msageha.net/docs`。

このファイルには、OpenAPI 文書に無い事実 (アクセスの制限・ペアリングの手順・トラブルシューティング) だけを書く。マクロの例は [commands.md](commands.md) にある。field の schema は OpenAPI 文書から引く。

## Request / response の schema

`https://switch2-controller.msageha.net/openapi.json` (サーバーのコードから生成) に、各 endpoint の field・型・必須・既定値・enum・応答コードの意味と、接続の振る舞いが日本語の説明付きで載っている。`state` と `mode` の各値の意味は `ConnectionState` と `ConnectionMode`、マクロの書式 (入力名・`LOOP`・`HOLD`・上限) は `MacroRequest` の `macro` の説明にある。文書全体を読まず、1 操作ずつ引く:

```bash
set -o pipefail
# 操作の一覧。文書の path は Base URL の path (/api) から始まる
curl -sSf -m 30 "https://switch2-controller.msageha.net/openapi.json" | jq -er '.paths | to_entries[]
  | .key as $p | .value | to_entries[] | select(.value | type == "object") | "\(.key | ascii_upcase) \($p)  \(.value.summary // "")"'

# 1 操作を $ref を展開して出す (<skill-dir>: この skill の SKILL.md のあるディレクトリ)
curl -sSf -m 30 "https://switch2-controller.msageha.net/openapi.json" | jq -e -f "<skill-dir>/scripts/openapi-operation.jq" --arg method post --arg path /api/macro
```

## OpenAPI 文書に無いエラー

| Status | 意味                                                                                                                                                                                                    |
| ------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 400    | `Host` header のホスト名を API が許可していない。VM の `/etc/switch2-controller-api.env` の `ALLOWED_HOSTS` に `switch2-controller.msageha.net` が無い。直せるのはユーザーだけ                          |
| 403    | HTML の本文なら reverse proxy が断った (許可していない端末の IP か、許可していない `Origin`)。API のエラーではない                                                                                      |
| 403    | `POST` の `Origin` header の scheme・ホスト・ポートが、要求の scheme と `Host` (ポートを含む) に一致しない (ブラウザで開いた別のサイトからの要求)。curl は `Origin` を付けないので通る                  |
| 413    | body が 1 MiB を超える                                                                                                                                                                                  |
| 502    | HTML の本文なら reverse proxy が API に接続できなかったか、壊れた応答を受け取った (API か VM が止まっている・名前を引けない等)。要求が API に届いたかは分からないので、入力系なら積まれたかも分からない |
| 504    | HTML の本文なら API が proxy の待ち時間 (300 秒) の内に応答しなかった。要求は API に届いていることがあるので、入力系なら積まれたかは分からない                                                          |

## ペアリング

ユーザーが頼んだときだけ行う。本体の操作は人間に依頼する。

1. `POST /pair` を送る。`503` が返っても待ち受けは後から作り直され (OpenAPI の `/api/pair` の `503`)、応答が途切れても待ち受けが始まっていることがあるので、どちらも `/status` で状態を確かめる。`/status` も読めなければ、待ち受けが残っているかもしれないとユーザーに伝える。
2. 人間に、Switch 2 で「コントローラー」→「持ちかた/順番を変える」を開いてもらう。
3. `/status` の `state` が `connected` で `pending_input_seconds` が 0 になったら (`a` がほかの入力の後に積まれて、画面が変わった後に届かないため)、`switch_address` (接続した機器) をユーザーに伝えて対象の Switch 2 かを確かめ、本体が「持ちかた/順番を変える」画面のままかを人間に確かめてもらう (前の接続や本体からの再接続でも `connected` になり、API の状態からは区別できないため)。どちらも確かめられたら、その `/status` の `input_epoch` を付けて `POST /press` で `a` を 1 回だけ押し (`409` なら入力が止められたか接続が替わったので、送り直さずにユーザーに伝え、送り直すかを確かめてから手順 3 の確認からやり直す)、画面が閉じたことを人間に確かめてもらう。
4. 対象でない機器が接続したら `a` を押さない。最初に接続した機器が再接続の対象になり、そのままだと以後の入力と再接続はその機器へ向かう。そのことをユーザーに伝え、対象の Switch 2 で手順 1 からやり直すか、`POST /disconnect` で止めるかを確かめ、対象を直すまで入力も再接続もしない。
5. ペアリングを終えずにやめるときは、`/status` を読み直す。`connected` なら、接続した機器 (`switch_address`) をユーザーに伝え、切るかを確かめる (`/disconnect` は待ち受けだけでなく、成立した接続も切る)。`connected` でなければ、`POST /disconnect` で待ち受けを止め、残った再接続の対象 (`switch_address`) をユーザーに伝える。

## トラブルシューティング

| 症状                                                                                        | 原因                                                                                                | 対処                                                                                                                                                                                                                                                                                                                                                                                                        |
| ------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `mode` が `reconnect`、`switch_bonded` が `true` で、待っても `/reconnect` の後も繋がらない | Switch 2 がスリープ中か電源オフ                                                                     | この API (Switch 1 世代の Pro Controller を模す) ではスリープを解除できない。本体の電源ボタンか Joy-Con 2 で起こすよう人間に頼む。起きれば自動で接続する。スリープが長いと試行の間隔が 60 秒まで延びているので、早くつなぐなら、起こしてもらった後に `/status` を読み、`mode` が `reconnect` のまま `connecting` なら `/reconnect` を 1 回送る (`reconnecting` は試行中なので待つ)                          |
| 同上                                                                                        | Switch 2 が「持ちかた/順番を変える」画面を開いている                                                | API から接続するときは、その画面を閉じておく必要がある。ホーム画面などに戻してもらう                                                                                                                                                                                                                                                                                                                        |
| Switch 2 が起きていて、その画面も閉じているのに、`reconnecting` と `connecting` を繰り返す  | Bluetooth アダプタの不調か、Switch 2 が接続を受けた直後に切っている                                 | API が自動でアダプタを USB でリセットして直すので待つ (10 分つながらないときと、Switch 2 が接続を受けた直後に切る失敗が 2 分続いたとき。続けてリセットするたびに、次までの時間は 3 時間まで延びる)。`GET /metrics` の `switch2_controller_adapter_resets_total` が増えた後もつながらないか、`/status` の `error` にリセットできない理由が出ていれば、アダプタの抜き差しをサーバーの管理者 (人間) に依頼する |
| `switch_bonded` が `false` で `connecting` のまま                                           | link key が無く、API から接続できない                                                               | Switch 2 から接続してくるのを待つ。来なければ、人間に「持ちかた/順番を変える」を開いてもらって再ペアリングし、上の「ペアリング」の手順 3 から進める (接続した機器を確かめてから `a` を押す)                                                                                                                                                                                                                 |
| 再ペアリングしても `connecting` のまま                                                      | 本体が以前の key で接続を繰り返している                                                             | まず人間に、Switch 2 の電源を切って入れ直してもらう (スリープでは足りない)。それでも繋がらなければ、「設定」→「コントローラーと周辺機器」→「コントローラーとの通信を切る」の後に再ペアリングする方法がある。純正品を含め、登録済みのコントローラーがすべて解除され、登録し直しが要るので、そのことを伝えて承諾を得てから依頼する                                                                            |
| `/reconnect` が `409`                                                                       | 再接続の対象が無いか、接続中に link key の無い相手を指定した (OpenAPI の `/api/reconnect` の `409`) | `/status` を読み直す (自動の再接続で既に繋がっていることがある)。対象が無ければペアリングが要る (ユーザーに確かめ、本体の操作は人間に依頼)。それ以外は状態をユーザーに伝えて判断を仰ぐ                                                                                                                                                                                                                      |
| `/pair` か `/reconnect` が `503`                                                            | サーバーが Bluetooth (bluetoothd・アダプタ) を使えない                                              | 少し待って `/status` を確かめる。続くならサーバーの管理者 (人間) に依頼する                                                                                                                                                                                                                                                                                                                                 |
| 入力を送ったのに Switch が反応しない                                                        | `202` は到達を保証しない (送った後に切断すると入力は捨てられる)                                     | 入力が届いたかはこの API では判別できない。再送は二重入力になりうるので、`/status` で `connected` を確かめたうえで、再送してよいかユーザーに確かめる                                                                                                                                                                                                                                                        |

## メトリクス

`GET /metrics` は Prometheus の text format で、回数は API が起動してから数えたもの (起動し直すと 0 に戻る) なので、今起きていることは、間を置いて 2 回読んだ差で見る。`switch2_controller_reconnect_attempts_total` の `result` で、Switch 2 が接続を受けない (`not_accepted`。スリープ中など) のか、受けた後に切る (`dropped`。起きている) のかを見分けられる。

## 制約

- 同時に接続できる Switch は 1 台 (コントローラー 1 個)。
