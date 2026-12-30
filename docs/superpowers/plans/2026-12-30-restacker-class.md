# restack / sync のクラス化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** restack の実行中に持ち回っている引数を `StackRestacker` と `StackScope` の 2 クラスにまとめる。挙動と出力は変えない。

**Architecture:** `StackRestacker` は 1 回の replay の文脈（trunk、topology、worktree、upstream）を持ち、事前チェックと replay を受け持つ。`StackScope` は「どの stack を対象にするか」を持つ。`run_stack_rebase` は手順を並べる関数として残す。

**Tech Stack:** Ruby（Spinel が受け付けるサブセット）、Spinel 2026.12.22.1 (955e161b)

**Spec:** 独立した設計書はない。この文書の「設計」が唯一の正である。

## Global Constraints

- `test/*.expected` のうち変えてよいのは `test/git-stack.rbs.expected` だけ。
- メッセージの文言と、git を呼ぶ順序を変えない。
- untyped の `RATCHET` は 0 のままにする。
- クラスから module のメソッドを呼ぶ時は `GitStack.` を付ける。
- クラスのメソッドに、module のメソッドと同じ名前を付けない。Spinel が module 側に結び付けた前例がある（#66）。
- 理由を書いたコメントは、説明対象のコードと一緒に移す。

## Review Focus

- `sync` がマージ済みブランチを外した後: `topology` と `original` が変わる。`StackRestacker` を先に作ると、古い値で replay してしまう。
- `drop`: 事前チェックは繋ぎ替え前の `topology` と `"drop"`、replay は読み直した `topology` と `"restack"` を使う。1 つのインスタンスで済ませると、衝突時の案内が間違う。
- `restack`: anchor の stack の上で実行しても、対象は今の stack だけ。anchor は動かさない。

いずれも既存のテスト（`merged_test`、`drop_test`、`conflict_test`、`anchor_sync_test`）が通る経路にある。Task 1 の Step 1 で、壊した時に落ちる事を確かめる。

## 設計

### `StackRestacker`（`lib/git_stack/restacker.rb`）

```ruby
StackRestacker.new(trunks, topology, held, onto, home, heal_orphans, verb)
#restack(root) -> String                       # skip したブランチ。1 行に 1 つ
#refuse_uncommitted!(roots, new_parent) -> nil
```

- 作った後にフィールドを書き換えない。`topology` を読み直したら新しく作る。
- `restack` は今の `restack_subtree`、`refuse_uncommitted!` は今の同名メソッドの中身を移す。
- `refuse_uncommitted!` の `verb == "sync"` は `@heal_orphans` に替える。`sync` だけが両方を満たすので、意味は同じである。
- `blocked` と `skipped` は `restack` のローカル変数のままにする。どちらも stack 1 つ分の状態で、次の stack に持ち越さない。

### `StackScope`（`lib/git_stack/scope.rb`）

```ruby
StackScope.current_stack(topology, branch) -> StackScope             # restack
StackScope.for_sync(topology, branch, trunks, all) -> StackScope     # sync
#roots -> Array[String]    #anchor -> String（なければ ""）    #outside -> Integer
```

- `run_stack_rebase` の冒頭にある `if anchor.empty?` の分岐を移す。
- `outside` は、対象外として残した orphan の数。
- マージ済みブランチを外した後の `roots` は、`run_stack_rebase` のローカル変数で持つ。scope は「最初に何を対象にしたか」を表し、書き換えない。

### `restack.rb` に残すもの

`run_stack_rebase`、`report_skipped!`、`scope_anchor`、`follow_anchor` と、末尾から切り出す次の 2 つ。

```ruby
self.return_home!(home, verb) -> nil                            # 元のブランチへ戻る。失敗したら die
self.advance_anchor(scope, trunks, onto, home, held) -> nil     # follow_anchor と、対象外の orphan の案内
```

---

### Task 1: `StackRestacker` を作る

**Files:**
- Create: `lib/git_stack/restacker.rb`
- Modify: `lib/git_stack/restack.rb`、`lib/git_stack/commands/drop.rb`、`bin/git-stack.rb`（`require_relative`）、`test/git-stack.rbs.expected`

**Interfaces:**
- Produces: 上の設計の `StackRestacker`。`restack_subtree` と module の `refuse_uncommitted!` は無くなる。

- [ ] **Step 1: 既存のテストが Review Focus を見ている事を確かめる**

  使い捨てのコピーで次を 1 つずつ壊し、CRuby のスナップショットに差分が出る事を見る。

  - `run_stack_rebase` で、マージ済みを外した後の `StackRepository.load_topology` を消す
  - `drop` の replay に渡す `"restack"` を `"drop"` にする
  - `restack` でも `scope_anchor` を引く

  差分が出ない項目があれば、その経路のシナリオを対応するテストファイルに足し、今のコードで `.expected` を作ってから先へ進む。

- [ ] **Step 2: `StackRestacker` を作り、2 つのメソッドを移す**

  引数を説明していたコメント（`verb`、`held`、`onto`、`home`、`topology`）は `initialize` の上にまとめる。

- [ ] **Step 3: 呼び出し元を替える**

  - `run_stack_rebase`: マージ済みの処理の**後**に 1 つ作り、事前チェックと全 stack の replay に使う。
  - `cmd_drop`: 事前チェック用（`"drop"`）と、`topology` を読み直した後の replay 用（`"restack"`）の 2 つを作る。

- [ ] **Step 4: 消えた名前を指すコメントを直す**

  `restack_subtree` への言及: `metadata.rb`、`topology.rb`、`restack.rb` の `report_skipped!`。

- [ ] **Step 5: 型を確かめ、golden を更新する**

  期待: 差分は、消えた 2 メソッドと `class GitStack::StackRestacker` の追加だけ。フィールドはすべて具体的な型で、untyped は 0。

- [ ] **Step 6: CI と同じ確認をする**

  CRuby のスナップショット、`spin test`、バイナリの fixture、`spinel-doctor` の 2 種類。すべて通る事。

- [ ] **Step 7: コミットする**

  `refactor: hold a restack's context in StackRestacker`

### Task 2: `StackScope` を作り、`run_stack_rebase` を手順だけにする

**Files:**
- Create: `lib/git_stack/scope.rb`
- Modify: `lib/git_stack/restack.rb`、`bin/git-stack.rb`、`test/git-stack.rbs.expected`

**Interfaces:**
- Consumes: Task 1 の `StackRestacker`
- Produces: 上の設計の `StackScope`、`GitStack.return_home!`、`GitStack.advance_anchor`

- [ ] **Step 1: `StackScope` を作り、`run_stack_rebase` の分岐を置き換える**

  「anchor がある時は、その stack と自分の orphan だけを対象にする」という説明は `for_sync` の上に移す。`{}` の初期値を避ける旨のコメントは、早期 return で不要になるので消す。

- [ ] **Step 2: `return_home!` と `advance_anchor` を切り出す**

- [ ] **Step 3: 型を確かめ、golden を更新する**

  期待: 増えるのは `StackScope` と上の 2 メソッドだけ。untyped は 0。

- [ ] **Step 4: Task 1 Step 6 の確認をもう一度し、コミットする**

  `refactor: name what a restack covers in StackScope`

- [ ] **Step 5: ユーザーの確認を得てから push し、PR を作る**

## この PR でしないこと

- `github_take_in!` とマージ済みの判定（`drop_merged!` など）のクラス化。この順で後続の PR にする。
- `restack` 本体（約 45 行）の分割。
- `Branch` クラス。#66 の計測で、配列に入れると `Array[untyped]` に広がると分かっている。
