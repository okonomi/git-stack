# コマンドのクラス化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 渡し回している `held` と `onto` をオブジェクトにし、20 個のコマンドを 1 コマンド 1 クラス 1 ファイルにする。人が読む時の認知負荷を下げるのが目的で、挙動と出力は変えない。

**Architecture:** 6 つの PR に分け、前の PR のブランチの上に次を積む。マージは待たない。途中では関数とクラスのコマンドが混在するが、違うのは `main` の `case` の呼び先だけである。

**Tech Stack:** Ruby（Spinel が受け付けるサブセット）、Spinel 2026.12.22.1 (955e161b)

**Spec:** 独立した設計書はない。この文書の「設計」が唯一の正である。

## Global Constraints

- メッセージの文言、終了コード、git と gh を呼ぶ順序と回数を変えない。
- リファクタリングのコミットで変えてよい `test/*.expected` は `test/git-stack.rbs.expected` だけ。
- untyped の `RATCHET` は 0 のままにする。
- 見つけた不具合や改善案は直さずに報告し、別の PR にする。例外はコメントの修正だけ。
- 理由を書いたコメントは、説明対象のコードと一緒に移す。

## 設計

### `Worktrees` と `TrunkRefs`

```ruby
Worktrees.load(here)                 # 今の other_worktree_checkouts
#holder_of(branch) -> String         # 今の worktree_of。空なら、ここで checkout できる

TrunkRefs.load(trunks)               # trunk_upstream_rows から作る
TrunkRefs.from_rows(rows)            # sync 用。rows を得た後、fetch してから作る
#ref_of(parent) -> String            # 今の parent_ref
#upstream_of(trunk) -> String        # 空ならローカルのブランチ
```

- 中の Hash は、それだけを返すクラスメソッドで作ってから `new` に渡す。1 つのメソッドの中で `{}` を埋めて `new` に渡すと、`untyped` が 24 に増えた。
- `StackSnapshot` の `parent_ref_of` と `upstream_of` は、`TrunkRefs` に尋ねる。

### コマンド

```ruby
module GitStack
  module Commands
    class Drop < Command
      def initialize(args)   # 引数を読むだけ。git を呼ばない。引数が無いコマンドは書かない
      def run                # 手順の見出しだけを並べる
      private                # 細部
```

- インスタンス変数にするのは、2 つ以上のメソッドが使う値だけ。1 つのメソッドで済む値はローカル変数にする。
- 親クラス `Command` に置くのは `info`、`die`、色付けだけ。他の module の関数には `GitStack.` を付け、何に頼っているかが呼び出しの所で分かるようにする。
- この短い名前を除き、クラスのメソッドに module のメソッドと同じ名前を付けない（#66）。
- 1 つのコマンドだけが使う手順は、そのクラスの `private` に移す。2 つ以上が使うものと、git、push、GitHub、引数の解釈の領域に属するもの（`push_branch`、`github_pr!`、`branch_name_taken?`、`follow_trunk_upstream_for_github`、`first_operand` など）は module の関数のまま残す。
- `main` の `case` と `max_operands` の二重の仕組みは残し、呼び先だけを `Commands::Drop.new(rest).run` に変える。

### `GitStack.` の付け忘れ

付け忘れはコンパイルを通り、その行を実行した時に初めて落ちる。テストが通らない分岐に残ると見逃すので、テストとは別に、クラスの中の修飾の無い呼び出しを、module の関数名と突き合わせて洗い出す。

---

## PR ごとの共通手順

- [ ] **1.** 移すコードをわざと壊したコピーを作り、テストが気付かない壊れ方を探す。見つけた穴は、先にテストのコミットとして塞ぐ。狙ったシナリオが落ちる事まで見る。
- [ ] **2.** 移す。消えた関数の名前（`cmd_drop` など）を挙げているコメントは、`test/binary_test.sh` の中も含めて直す。golden を更新し、差分が意図した物だけで、untyped が 0 である事を確かめる。
- [ ] **3.** `GitStack.` の付け忘れを洗い出す。
- [ ] **4.** git と gh の呼び出しが、順序も回数も `main` と同じ事を確かめる。
- [ ] **5.** CI と同じ確認をする。CRuby のスナップショット、`spin test`、バイナリの fixture、`spinel-doctor` の 2 種類。
- [ ] **6.** 新しい目のレビュアーに、ブランチ全体を見てもらう。
- [ ] **7.** push し、前の PR のブランチに向けて PR を作る。マージはユーザーがする。

## PR 1: `Worktrees` と `TrunkRefs`

- Create: `lib/git_stack/trunk_refs.rb`
- Modify: `worktrees.rb`、`trunks.rb`、`topology.rb`、`restacker.rb`、`github_intake.rb`、`merged_branches.rb`、`merged.rb`、`restack.rb`、`commands/{create,drop,submit}.rb`、`bin/git-stack.rb`
- 消える関数: `other_worktree_checkouts`、`worktree_of`、`trunk_onto_refs`、`parent_ref`。これらの名前を挙げているコメントも直す。
- 特に確かめる事: `sync` は fetch の後に upstream の有無を見る。`sync` が fetch で初めて得る upstream を使う事。

## PR 2: `Command` と 9 個のコマンド

- Create: `commands/command.rb`、`commands/{create,up,down,parent,track,untrack,mode,version,help}.rb`
- Delete: `commands/navigate.rb`
- `children_of` と `named_children_of` は `metadata.rb` から `Up` へ移す。
- `print_parent_note` と `effective_parent` は `Parent` と `Down` が使うので関数に残す。
- 特に確かめる事: `up` の選択肢が複数ある時の終了コード 1。`create` の途中で失敗した時の後始末。

## PR 3: trunk と anchor の 5 個

- Create: `commands/{init,plant,fell,anchor,unanchor}.rb`
- `report_trunks` と `check_trunk_repeats!` は複数のコマンドが使うので `trunks.rb` へ移す。
- `standby_parent`、`refuse_adoption!`、`adopt_stacks!` は `Anchor` へ移す。
- `cmd_anchor` の説明が `standby_parent` の上に残っているのを、`Anchor` に付け直す。
- 特に確かめる事: 引数の無い `unanchor` は、`anchor` と同じ一覧を出す。今は `configured_anchors` を 2 回読むので、その回数も保つ。

## PR 4: `drop`、`submit`、`merge`

- Create: `commands/{drop,submit,merge}.rb`
- `cmd_drop` は 68 行で一番長い。繋ぎ替え、restack、ref の削除、元のブランチへ戻る手順に分ける。
- `own_range` は `Submit` へ移す。
- 特に確かめる事: `drop` は設定を書き換えた後に `topology` を読み直し、`StackRestacker` も作り直す。

## PR 5: `tree`

- Create: `commands/tree.rb`。`lib/git_stack/tree.rb` には、`parent` と `down` も使う `parent_note` と `print_parent_note` だけを残し、`parent_note.rb` に改名する。
- `cur` と `snapshot` をインスタンス変数にし、描画のメソッドの引数を減らす。描画だけのクラスは作らない。
- 特に確かめる事: 今のコードには、Hash や詰めた文字列を使うと型が広がったので配列を並べた、というコメントがある。その形を保つ。

## PR 6: `restack` と `sync`

- Create: `commands/{restack,sync}.rb`
- `run_stack_rebase` は、`heal_orphans` で `sync` と `restack` を 6 か所で切り替えている。2 つの手順に分け、この切り替えを無くす。
- 2 つが共有する `return_home!` と `report_skipped!` は関数に残す。`surviving_roots`、`prune_merged!`、anchor を進める処理は `Sync` へ移す。
- `fetch_trunk_remotes` を呼ぶのは `Sync` だけになる。使われなくなる引数 `fetch` と、その説明を消す。
- 特に確かめる事: マージ済みのブランチを外した後は、読み直した `topology` で以降の手順を行う。`restack` は fetch をしない。

## この計画でしないこと

- `Branch` クラス。#66 で、`Branch` を入れた配列の型が広がると分かっている。
- `git`、`output`、`metadata`、`push`、`github` の関数群のクラス化。持ち回る状態が無い。
- `main` の振り分けの作り替え。
