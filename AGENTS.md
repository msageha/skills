# AGENTS.md

このリポジトリ (Agent Skills 集) 固有の作業規約。ユーザー共通の規約は `~/.config/agents/AGENTS.md` (chezmoi 管理) にあり、ここには複製しない。

## 構成

- 各 skill は `<name>/SKILL.md` と、必要なら `<name>/references/*.md`・`<name>/scripts/` から成る 1 ディレクトリ。frontmatter の `name` はディレクトリ名と一致させる。
- skill が実行時に使うコマンドは frontmatter の `metadata.openclaw.requires.bins` に、1 行 1 コマンドのブロック形式の列 (`- <command>`) で挙げる。OpenClaw はコマンドの欠けた skill を読み込まず、`scripts/install-skills.sh` はこの列から PATH に無いコマンドを配置の時に警告する (YAML の parser を使わないので、`bins` をほかの書き方にすると読めずに警告し、上位の key から flow 形式にすると検査が漏れる)。
- skill は 1 ディレクトリ単位で symlink または copy されて使われるため、self-contained に書く。他 skill への参照は、同時に配置される前提の `../<skill>/` に限る (cognitive-rhythm-writing が japanese-tech-writing を読む形)。このリポジトリに無い user-scope の skill (clear-writing・pdf 等) は、パスではなく名前で「使えるなら」と参照し、無い環境でも skill が動くようにする。
- REST 系 skill は SKILL.md (要点と endpoint 表)・`references/api-reference.md`・`references/commands.md` (curl 例) の 3 層。Base URL や「確認してから実行する操作」など安全に関わる事実は 3 層で一致させる。
- REST 系 skill (cuble・daikin・deco・popin-aladdin・stirling-pdf・epgstation・switch2-control・pihole) の api-reference には、サーバーが配信する OpenAPI の場所と、1 操作を `$ref` 解決込みで抜き出す `scripts/openapi-operation.jq` の呼び出し例、OpenAPI に無いか誤っている事実 (エラー・単位・配置の事実・多段手順・実機の挙動) だけを書き、OpenAPI にある field・型・必須・default・enum は転記しない。転記は版が上がるたびに実装とずれるため。SKILL.md の endpoint 表はよく使う操作の案内で、呼ぶ前に OpenAPI を引かせる。Pi-hole の OpenAPI はファイルをまたいで `$ref` を張る複数の YAML なので、pihole は `scripts/openapi-bundle.sh` (`yq` を使う) で 1 つの JSON にまとめてから引く。
- `scripts/openapi-operation.jq` は上の 8 skill が同じ内容で持つ (copy で配置されると skill の外を参照できないため)。変えるときは 8 つを揃えて変える。一致は prek の hook が検査する。
- リポジトリ直下の `scripts/` は配布 (install) 用で、skill 本体からは参照しない。

## 変更時の手順

- skill を追加・改名・削除したら README の表を更新し、`mise run install-<agent>` で配置し直す。改名・削除で残る symlink と copy は `scripts/install-skills.sh` が prune する (copy はこのスクリプトが印を付けたものだけ)。
- `mise.toml` の tasks を変えたら `mise run docs` で README のタスク一覧を再生成する (pre-commit hook でも実行される)。
- references に書く事実と commands.md の例 (path・method・body) は、live の OpenAPI (cuble・daikin・deco・popin-aladdin・switch2-control は `/openapi.json`、Stirling PDF は `/v1/api-docs`、EPGStation は `/api/docs`、Pi-hole は `/api/docs/specs/main.yaml` から辿る YAML) か実リクエストで裏取りしてから書く。OpenAPI と食い違う事実は、実装 (upstream のソース) で確かめてから書く。

## 検証

- `mise run pre-commit` (dprint・jactionlint・zizmor・typos・task-docs 同期・OpenAPI の写しの検査・基本 hook) を通す。
- `scripts/install-skills.sh` を変えたら shellcheck と、一時ディレクトリでの link / copy / prune の実行で確認する。
