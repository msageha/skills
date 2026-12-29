---
name: switch2-control
description: "Nintendo Switch 2 を LAN 上の HTTP API 経由で Pro Controller として操作する。ボタン入力・スティック・マクロ実行・接続管理。Switch 2 / ゲーム機の操作依頼で使用。"
metadata:
  openclaw:
    emoji: "🎮"
    requires:
      bins:
        - curl
        - jq
---

# switch2-control

LAN 内の VM で動く switch2-controller-api (Bluetooth で Pro Controller を模す REST API) を通じて、Nintendo Switch 2 にボタンとスティックの入力を送る。

Base URL: `https://switch2-controller.msageha.net/api` (認証は無い)。reverse proxy は許可した LAN の端末の IP からの接続だけを通し、`Origin` が付いていれば `https://switch2-controller.msageha.net` と一致する要求だけを通す (`null` も断る)。nginx の HTML の `403` はこれによるもので、API のエラーではない。

## 要点

- 下の表はよく使う操作と endpoint の対応で、各操作が受け取る値と返す値は live の OpenAPI 文書が正となる。この作業でまだ引いていない操作を呼ぶ前に、その parameter・body・応答を文書で確かめ (引き方は api-reference)、ここの例と文書が食い違えば文書に従う。表に無い操作も文書から探す。ただし、入力を止める `POST /clear` は、文書を引くのを待たずに commands.md の形で送る (取得を待つ間も入力は進むため)。
- 接続状態は `GET /status` で判定する。`state` が `connected` のときだけ入力を受け付け、ほかの状態では入力系 (`/clear` を除く) が `409` を返す。`mode` は API が保とうとしている接続 (`reconnect` / `pairing` / `stopped`)、`switch_address` は再接続の対象の Switch で、どちらも今の接続の状態ではない。各値の意味は OpenAPI 文書にある (api-reference)。
- 接続状態を聞かれただけなら、`GET /status` で観測した状態を答え、何も変えない。
- `mode` が `reconnect` なら、接続が切れても API が自動で接続し直す。接続の復旧を頼まれたときか、頼まれた入力に要るのに `connected` でないときは、`mode` で分ける。
  - `reconnect`: まず 60 秒ほどおいて `/status` を読み直し、その時点の `state`・`mode`・`bluetooth.switch_bonded` で決める (`POST /reconnect` は接続の試みと待ち受けを作り直すので、進んでいる復旧を中断しうる)。`state` が `initializing`・`reconnecting` (API から接続している最中) か、`switch_bonded` が `false` で `connecting` (Switch 2 から接続してくるのを待つ正常な状態) なら、送らずに待つ。`disconnected`・`crashed` か、`switch_bonded` が `true` で `connecting` なら `POST /reconnect` を送り、15〜60 秒おいて確かめる。`switch_bonded` が `true` のときは、つながるまで `reconnecting` と `connecting` を繰り返し (Switch 2 のスリープ中もこれが正常)、Switch 2 が接続を受けない失敗が続くと、試行の間隔が 60 秒まで延びる。`/reconnect` は試行を作り直してその間隔を 10 秒に戻すが、Switch 2 を起こすことはできないので、1 回送ってもつながらなければ、続けて送らない。`409` が返ったら `/status` を読み直す。読み直した `mode` が `reconnect` でなくなっていたら、下の `pairing` / `stopped` に従う。復旧しなければ api-reference のトラブルシューティングに従う。
  - `pairing` / `stopped`: `POST /reconnect` はペアリングの待ち受けを取り消すか、ユーザーが止めた接続を再開するので、送る前にユーザーに確かめる。
- Switch 2 のスリープはこの API からは解除できない。本体の電源ボタンなどで起こすよう人間に頼む (api-reference のトラブルシューティング)。ペアリングと再ペアリングも本体の画面操作が要るので、人間に依頼する。
- `POST /pair` は今の接続を切り、電波の届く範囲の機器のペアリングを自動で承認して待ち受ける。最初に接続した機器が再接続の対象になる。ユーザーがペアリングを頼んだときだけ送り、手順は api-reference の「ペアリング」に従う。ペアリングを終えずにやめるときの後始末 (`POST /disconnect` で待ち受けを止める) も、その手順に従う。`/disconnect` が止めるのは Switch との接続と待ち受けで、API が動いている間、Bluetooth アダプタは近くの機器から見つけられ、そのペアリングを自動で承認し続ける。ほかの場面の `POST /disconnect` は、今の接続を切り、`/reconnect` か `/pair` を送るまで自動の再接続も止めるので、ユーザーが頼み、切れることを確かめたときだけ送る。
- 入力 (`/press`・`/stick`・`/macro`) には、送る入力を決めるときに `GET /status` で読んだ `input_epoch` を付け、後で読み直した値に付け替えない。`input_epoch` は接続が替わったとき (同じ Switch への再接続を含む) と `/clear` で入力を止めたときに変わり、読んだ後に変わっていれば API が積まずに `409` を返すので、確かめた接続の外へ入力が届かない。入力の `409` は積まれていないことを示す。入力が止められたか接続が替わり、画面の状態も変わりうるので、読み直した `/status` をユーザーに伝え、送り直すかを確かめる (`connected` でなければ、送り直す前に接続の扱い (上) に従う)。
- 入力系の `202` は入力の列に積んだことだけを示し、実行の完了も Switch への到達も示さない。この API には入力の効果を観測する手段が無いので、報告では「`202` で受け付けられた」と、送る前に `/status` で観測した `state` を伝え、「効いた」とは言わない。送った後に接続が切れると、積んであった入力は捨てられる。
- 入力を送る要求がタイムアウトや接続の途絶、reverse proxy の `502`・`504` (API の応答を受け取れなかった) で終わったときは、入力が積まれたかが分からない (`input_epoch` は同じ接続への二重の入力を防がない)。再送は二重入力になりうるので、送り直す前にユーザーに確かめる。`429` (実行を待つ入力が 60 秒分を超えている) は積まずに断ったものなので、`/status` の `pending_input_seconds` が 60 以下になるのを待って、同じ body (同じ `input_epoch`) で送り直してよい。
- `home` (マクロ内では `HOME`) はゲームを中断してホーム画面に戻すので、ユーザーが指示したときだけ送る。
- 続けて送る入力はマクロ (`POST /macro`) にまとめる。マクロは入力の間の待ち時間と同時押しを 1 つの要求の中で指定でき、別々の要求で送ると入力の間隔が要求の届く時刻に左右される。
- `POST /clear` は実行中と待っている入力を捨て、押している入力を離す。ユーザーが止めるよう頼んだときか、捨ててよいと確かめたときだけ送る。止める対象を決めたとき (ユーザーに確かめる前) に `/status` で読んだ `input_epoch` を付けて送り、後で読み直した値に付け替えない。`202` は要求を受け付けたことだけを示し、止める処理は後から進む。`409` は、読んだ後に入力が止められたか接続が替わり、読んだ時点の入力は捨てられていることを示すので、止め直さない (その後に積まれた入力は止めない)。応答が届かず (タイムアウト・接続の途絶・reverse proxy の `502`・`504`) 止めたかが分からないときは、`202` か `409` が返るまで同じ `input_epoch` で送り直し、それまで次の入力を送らない (前の要求が処理済みなら再送は `409` になる。遅れて届いた前の要求は、同じ `input_epoch` で作った次の入力を止めうる)。数回送り直しても応答が無ければ、止めたかが分からないことをユーザーに伝えて止まる。接続していなければ `input_epoch` は `null` で、積まれた入力も無いので送らない。

## 主要操作

| 操作                                                                         | Endpoint           |
| ---------------------------------------------------------------------------- | ------------------ |
| 接続状態 (`state`・`mode`・`player`・待っている入力の秒数・Bluetooth の状態) | `GET /status`      |
| ボタンを押す (同時押しは配列)                                                | `POST /press`      |
| スティックを倒す (`x`, `y` は右・上が正)                                     | `POST /stick`      |
| マクロ (複数入力のシーケンス)                                                | `POST /macro`      |
| 実行中と待っている入力を捨て、押している入力を離す                           | `POST /clear`      |
| 再接続の対象の Switch へ接続し直す                                           | `POST /reconnect`  |
| 新規ペアリングを待ち受ける (人間の操作が要る)                                | `POST /pair`       |
| 切断し、自動の再接続も止める                                                 | `POST /disconnect` |
| 再接続の試行・アダプタのリセットの回数 (つながらない原因の切り分け)          | `GET /metrics`     |
| サーバーの生存 (Bluetooth には触れない)                                      | `GET /health`      |

ボタン名は `a` `b` `x` `y` `l` `r` `zl` `zr` `plus` `minus` `home` `capture` `l3` `r3` (スティック押し込み) `up` `down` `left` `right` (十字キー)。マクロ内では大文字の別表記を使う。マクロの書式は OpenAPI 文書の `MacroRequest` (api-reference)、例は commands.md にある。

各操作の request / response の schema の引き方、エラー、ペアリングの手順、トラブルシューティングは [references/api-reference.md](references/api-reference.md)、そのまま実行できる curl の例は [references/commands.md](references/commands.md) にある。
