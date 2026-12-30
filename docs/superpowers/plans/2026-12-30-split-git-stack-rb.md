# bin/git-stack.rb の責務別分割 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 3302 行の `bin/git-stack.rb` を、挙動も型も変えずに `lib/git_stack/` 以下の 25 ファイルへ分け、全体を `module GitStack` に入れる。

**Architecture:** `bin/git-stack.rb` にはファイル冒頭の説明、定数 `PROG` / `VERSION` / `SPINEL_REF`、dispatch（`COMMAND_FLAGS` から `main(ARGV)` まで）だけを残し、ほかを `require_relative` で読む。先にトップレベルの `def` のまま移し（Task 1）、次に全体を `module GitStack` で包んで `def self.` にする（Task 2）。

**Tech Stack:** Ruby（Spinel が受け付けるサブセット）、Spinel 2026.12.22.1 (955e161b)

**Spec:** 独立した設計書はない。この文書の「配置」が唯一の正である。

## Global Constraints

- Task 1 は移動だけにする。メソッド本体、直前のコメント、クラスの中身を一文字も変えない。
- メソッド名の変更とメソッドの抽出はこの PR でしない。
- module は `GitStack` 1 つだけにする。`GitStack::Git` のような細分化はしない。
- module のメソッドは `def self.` で書く。`extend self` と `module_function` は Spinel での型を確かめていない。
- `SPINEL_REF = ""` は `bin/git-stack.rb` に残す。`Formula/git-stack.rb` がこの行を書き換える。その正規表現は行頭から始まるので、インデントする Task 2 で一緒に直す。
- `test/*_test.rb.expected` と `test/binary_test.sh.expected` は 1 バイトも変えない。
- untyped の `RATCHET` は 0 のままにする。
- `lib/` の各ファイルは `# frozen_string_literal: true` で始める。この指定はファイル単位でしか効かない。
- `spinel-doctor` は同時に 2 つ走らせない。一時ファイルを共有していて結果が混ざる。

## Review Focus

- README の `install -m 0755 bin/git-stack.rb ...` で 1 ファイルだけコピーした人: `require_relative` で落ちる。手順を symlink に替える（Task 3）。
- symlink 越しの起動: 実行権限があり、リンク先の実体から `lib/` が見つかること（Task 3 Step 3）。
- Homebrew のビルド: `SPINEL_REF` の行が `bin/` に残り、`version` が刻印を表示すること（Task 2 Step 5）。
- `GitStack.` の付け忘れ: その経路を通るまで `NameError` が出ない。golden の untyped 増加と `spinel-doctor` で見つける（Task 2 Step 4、6）。

## 配置

範囲は、元ファイルでの最初の定義から最後の定義まで。間にある定義と定数、直前のコメントも一緒に移す。ファイル内の順序は元の順のままにする。

| ファイル（`lib/git_stack/`） | 移すもの |
|---|---|
| `output.rb` | `color_enabled?` 〜 `info` |
| `git.rb` | `sh` 〜 `ahead_behind` |
| `trunks.rb` | `configured_trunks` 〜 `ref_label` |
| `anchors.rb` | `configured_anchors` 〜 `refuse_anchor_parent!` |
| `push.rb` | `push_remote_for` 〜 `push_branch` |
| `sync_mode.rb` | `SYNC_MODES` 〜 `refuse_github_fork!` |
| `github.rb` | `gh_api` 〜 `github_take_in!`、`follow_trunk_upstream_for_github`、`github_register!` |
| `worktrees.rb` | `other_worktree_checkouts` 〜 `worktree_of` |
| `metadata.rb` | `get_parent` 〜 `effective_parent` |
| `ahead_behind.rb` | `tab_head` 〜 `ahead_behind_index` |
| `topology.rb` | `StackTopology`、`StackRepository`、`StackSnapshot` |
| `tree.rb` | `tree_marker`、`tree_name`、`parent_note` 〜 `print_order`、`cmd_tree`、`print_anchor_row` |
| `operands.rb` | `arg0` 〜 `operand?` |
| `replay.rb` | `resolve_stack_base` 〜 `fast_forward!` |
| `merged.rb` | `own_base` 〜 `note_finished` |
| `restack.rb` | `restack_subtree` 〜 `follow_anchor` |
| `commands/init.rb` | `report_trunks` 〜 `cmd_init` |
| `commands/anchor.rb` | `cmd_plant` 〜 `cmd_unanchor` |
| `commands/create.rb` | `cmd_create` |
| `commands/mode.rb` | `cmd_mode` |
| `commands/navigate.rb` | `cmd_parent` 〜 `cmd_up` |
| `commands/submit.rb` | `cmd_merge`、`cmd_submit`、`own_range` |
| `commands/sync.rb` | `cmd_restack`、`cmd_sync` |
| `commands/drop.rb` | `cmd_drop` |
| `commands/help.rb` | `cmd_version`、`cmd_help` |

`bin/git-stack.rb` は `require "set"` と定数の後に、25 本の `require_relative "../lib/git_stack/..."` を並べる。

---

### Task 1: 配置どおりに移す

**Files:**
- Create: 上の表の 25 ファイル
- Modify: `bin/git-stack.rb`、`test/git-stack.rbs.expected`

**Interfaces:**
- Produces: 既存のトップレベルメソッドとクラスすべて。名前も引数も変わらない。

- [ ] **Step 1: ブランチを作る**

  `git switch -c refactor/split-lib`

- [ ] **Step 2: 表のとおりに移す**

- [ ] **Step 3: 行が増減していないことを確かめる**

  ```bash
  diff <(git show main:bin/git-stack.rb | grep . | sort) \
       <(cat bin/git-stack.rb $(find lib -name '*.rb') | grep . | sort)
  ```

  期待: 差分は `require_relative` 25 行と `# frozen_string_literal: true` 25 行の追加だけ。

- [ ] **Step 4: 型が変わっていないことを確かめ、golden を更新する**

  ```bash
  spinel --emit-rbs bin/git-stack.rb --output="$SCRATCH/emitted.rbs"
  diff <(sort test/git-stack.rbs.expected) <(sort "$SCRATCH/emitted.rbs")
  ```

  期待: 差分なし。golden は定義順に出るので、並べ替えずに比べると移動した行が差分になる。確認後に `emitted.rbs` で golden を置き換える。

- [ ] **Step 5: CI と同じ確認をする**

  - `test/*_test.rb` 23 本を CRuby で実行し、各 `.expected` と一致する
  - `spin test` が通る
  - `spin build` の後、`test/binary_test.sh` の出力が `.expected` と一致する
  - `spinel-doctor --skip unresolved bin/git-stack.rb` が clean、`--only unresolved` にこのリポジトリの行がない
  - `grep -c '^SPINEL_REF = ""$' bin/git-stack.rb` が 1

- [ ] **Step 6: コミットする**

  `refactor: split bin/git-stack.rb into lib/git_stack`。本文に、移動だけであることと golden の差分が並び順だけであることを書く。

### Task 2: 全体を `module GitStack` に入れる

**Files:**
- Modify: `bin/git-stack.rb`、`lib/git_stack/**/*.rb`、`Formula/git-stack.rb:32`、`test/git-stack.rbs.expected`

**Interfaces:**
- Consumes: Task 1 の配置
- Produces: `GitStack.<既存のメソッド名>`、`GitStack::StackTopology`、`GitStack::StackRepository`、`GitStack::StackSnapshot`。入口は `GitStack.main(ARGV)`。

- [ ] **Step 1: 各ファイルの中身を `module GitStack` で包み、1 段インデントする**

  トップレベルの `def x` を `def self.x` にする。`bin/git-stack.rb` では定数と dispatch をそれぞれ `module GitStack` に入れ、`require_relative` の列はその間、module の外に置く。最終行は `GitStack.main(ARGV)` にする。

- [ ] **Step 2: `topology.rb` の 3 クラスから module のメソッドを呼ぶ箇所に `GitStack.` を付ける**

  対象: `unpack_lines`、`pack_lines`、`tab_head`、`tab_tail`、`die`、`trunk_onto_refs`、`trunk_upstream_rows`、`ahead_behind_index`、`ahead_behind_chunk`、`parent_ref`、`scan_stack_config`、`existing_branches`。`children_of` はクラス自身のメソッドなので付けない。定数にも付けない。module のメソッドどうしの呼び出しも変えない。

- [ ] **Step 3: `Formula/git-stack.rb` の書き換えをインデントに対応させる**

  正規表現を `/^  SPINEL_REF = ".*"$/`、置換後を `  SPINEL_REF = "#{rev}"` にする。

- [ ] **Step 4: 型を確かめ、golden を更新する**

  出力から `self.`、`private `、`GitStack::`、`GitStack_` と行頭の空白を除き、並べ替えて旧 golden と比べる。期待: 差分は `class Object` が消えて `module GitStack` が増えることだけ。untyped は 0。untyped が増えたら Step 2 の付け忘れを疑う。

- [ ] **Step 5: formula の刻印を確かめる**

  使い捨てのコピーで、Step 3 と同じ置換を `abcdef1` で行い、`spin build` したバイナリの `version` を実行する。期待: `built with spinel abcdef1`。

- [ ] **Step 6: Task 1 Step 5 の確認をもう一度する**

  `SPINEL_REF` の行数は `grep -c '^  SPINEL_REF = ""$' bin/git-stack.rb` で数える。

- [ ] **Step 7: コミットする**

  `refactor: put git-stack in a GitStack module`。本文に、`git show -w` でインデント以外の差分だけを見られることを書く。

### Task 3: 分割に合わせて説明を直す

**Files:**
- Modify: `bin/git-stack.rb`（実行権限）、`README.md`（Install の導入文と「Ruby script」）、`lib/git_stack/*.rb` の区切りコメント

- [ ] **Step 1: 古くなった `# --- xxx ---` の区切り線を消す**

  区切り線に続く説明文は残す。`bin/git-stack.rb` の `dispatch` の区切りも残す。

- [ ] **Step 2: README を直す**

  - "a single self-contained Ruby script (`bin/git-stack.rb`)" を、入口が `bin/git-stack.rb`、本体が `lib/git_stack/` にある説明へ替える。
  - `install -m 0755 ...` を checkout への symlink に替える: `ln -s "$PWD/bin/git-stack.rb" /usr/local/bin/git-stack`。checkout を残しておく必要があることも書く。
  - `chmod +x bin/git-stack.rb` もコミットする。今は 100644 で、`install -m 0755` が権限を付けていたため、symlink だけでは起動しない。

- [ ] **Step 3: symlink で動くことを確かめる**

  一時ディレクトリに `git-stack` という名前で symlink を置き、`PATH` に足して `git stack version` を実行する。期待: `command -v git-stack` が symlink を指し、出力に `built with spinel` が**出ない**。出たら Homebrew 版が動いている。

- [ ] **Step 4: golden との比較（並べ替えなし）と Task 2 Step 6 の確認をもう一度実行し、コミットする**

  期待: golden にも `.expected` にも差分なし。コミット: `docs: describe the split layout`

- [ ] **Step 5: ユーザーの確認を得てから push し、PR を作る**

## この PR でしないこと

- `github_take_in!` や `run_stack_rebase`（各 75 行）などの長いメソッドの分割
- `StackTopology`（約 300 行）の分割
- PR #66 と `rubocop` ブランチの追従。どちらも保留中で、再開時に rebase が要る。
