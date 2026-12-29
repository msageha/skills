# skills

[Agent Skills](https://docs.claude.com/en/docs/claude-code/skills) 集。Claude Code / Codex / Antigravity / OpenClaw / Grok から使う (Grok は `~/.claude/skills` と `~/.agents/skills` を読むので、`install-claude` か `install-codex` の配置を使う)。

## Skills

| Skill                                                 | 用途                                                                                                                                                                                                                                               |
| ----------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [cuble](cuble/)                                       | Panasonic cuble（ドラム式洗濯乾燥機）を REST API 経由で管理。運転の状態・残り時間・洗剤タンクの残量低下・アプリのお知らせの確認、運転の開始・予約、わが家流コースと洗剤・柔軟剤の自動投入の設定                                                    |
| [daikin](daikin/)                                     | ダイキン MCK706A-W（加湿空気清浄機）を REST API 経由で管理。温湿度・空気質センサーの今の値と推移の取得、電源・加湿切替・コース・風量・湿度設定の変更                                                                                               |
| [deco](deco/)                                         | TP-Link Deco BE85（メッシュルーター）を REST API 経由で管理。ネットワーク状況とその推移・接続クライアント・Wi-Fi ON/OFF/設定変更・システムログ・ファームウェア確認/更新・速度測定・LED・DHCP 予約/ポート転送など luci・Deco アプリの各操作・再起動 |
| [epgstation](epgstation/)                             | EPGStation（TV録画サーバー）を REST API 経由で操作。番組検索・録画予約・自動録画ルール管理                                                                                                                                                         |
| [pihole](pihole/)                                     | Pi-hole（DNS 広告ブロッカー）v6 REST API 経由の管理。ブロック状況・クエリログ・許可/拒否リスト                                                                                                                                                     |
| [popin-aladdin](popin-aladdin/)                       | popIn Aladdin（照明一体型プロジェクター）を REST API 経由で操作。シーリングライト・再生/音量・メディアキャスト・リモコン/文字入力・アプリ起動・スクリーンショット・電源 OFF                                                                        |
| [stirling-pdf](stirling-pdf/)                         | Stirling PDF サーバーでの PDF と Markdown / 画像 / Word / HTML の相互変換と圧縮。Stirling PDF を名指ししたときは結合・分割・OCR なども                                                                                                             |
| [switch2-control](switch2-control/)                   | Nintendo Switch 2 を LAN 上の HTTP API 経由で Pro Controller として操作                                                                                                                                                                            |
| [codex-model-profiles](codex-model-profiles/)         | codex CLI のプロファイルで既定以外のモデル (Sakana fugu) を呼ぶ。ユーザーがモデルを名指ししたときや委譲先に指定したときに使う                                                                                                                      |
| [japanese-tech-writing](japanese-tech-writing/)       | 日本語の技術書・記事の原稿の文章規範。整形・パラグラフライティング・論証の厳密さ・LLM っぽい空句の禁止などを定める (文の書き方の一般則は clear-writing に従う)                                                                                     |
| [cognitive-rhythm-writing](cognitive-rhythm-writing/) | 読み物として読ませる章・記事の順序と構成 (未回収の問いを立てて返す順序) の規範。japanese-tech-writing と併用                                                                                                                                       |

## 使い方

`mise run install-<agent>` (下のタスク一覧) で各エージェントの skills ディレクトリに全 skill を配置する。プロジェクト単位で使うなら、skill ディレクトリをそのプロジェクトの skills ディレクトリ (Claude Code は `.claude/skills/`) に置く。cognitive-rhythm-writing は japanese-tech-writing を同じ階層から読むので、両方を置く。詳細は各 skill の `SKILL.md` を参照。

`install-openclaw` は、git が追跡しているファイルだけをコピーする (git に追加していない skill があれば、配置せずに止まる)。配置したコピーには配置元を書いた印 (`.installed-from`) を置く。印のあるコピーは実行のたびに置き換わるので、配置先で足したファイルは残らない。配置先に印の無い同名のディレクトリ (別の方法で置いた skill) があれば上書きせずに止まるので、そのディレクトリを消してから実行し直す。link の `install-*` も、配置先に他所を指す同名の symlink があれば止まる。

どの `install-*` も、配置の後に、各 skill が SKILL.md の `metadata.openclaw.requires.bins` に挙げたコマンド (`curl`・`jq` 等) が PATH にあるかを確かめ、無ければ skill 名とコマンド名を warning として出す。配置は止めないので、出たコマンドを入れれば、配置し直さずにその skill が動く。

## タスク

タスクは `mise run <task>` で実行する。`mise.toml` の `[tasks]` を変更した場合は
`mise run docs` を実行し、以下の一覧を更新する (pre-commit hook からも自動実行される)。

<!-- dprint-ignore-start -->
<!-- mise-tasks -->
## `docs`

- **Usage:** `docs`

README.md のタスク一覧を mise.toml から生成し直す

## `install-agy`

- **Usage:** `install-agy`

Symlink all skills into ~/.gemini/config/skills

## `install-claude`

- **Usage:** `install-claude`

Symlink all skills into ~/.claude/skills

## `install-codex`

- **Usage:** `install-codex`

Symlink all skills into ~/.agents/skills (Codex reads it whatever CODEX_HOME is)

## `install-openclaw`

- **Usage:** `install-openclaw`

Copy all skills into ~/.openclaw/workspace/skills (its loader rejects symlinks that resolve outside the workspace unless skills.load.allowSymlinkTargets is set)

## `pre-commit`

- **Usage:** `pre-commit`

全ファイルに pre-commit の hook を実行する (CI の prek job と同じ検査)
<!-- /mise-tasks -->
<!-- dprint-ignore-end -->

## License

Copyright (C) 2026 Mizuki Sango (msageha)

[AGPL-3.0-only](LICENSE) で公開する。配布するときは、著作権表示を残し、受け取る人にソースコードを同じライセンスで提供する必要がある。改変版をネットワーク越しに使わせるときも、使う人にソースコードを同じように提供する必要がある。

次の 2 つは、[k16shikano](https://github.com/k16shikano) 氏が gist で公開している skill を元に書き換えたもの (元の gist は Unlicense)。

- [japanese-tech-writing](japanese-tech-writing/): [元の gist](https://gist.github.com/k16shikano/fd287c3133457c4fd8f5601d34aa817d)
- [cognitive-rhythm-writing](cognitive-rhythm-writing/): [元の gist](https://gist.github.com/k16shikano/eb2929f13ed19c97188393d297be8432)
