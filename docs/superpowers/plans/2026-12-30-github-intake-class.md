# github stack の取り込みのクラス化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 75 行の `github_take_in!` を `GithubIntake` クラスに移し、段階ごとのメソッドに分ける。挙動と出力は変えない。

**Architecture:** 1 つの github stack につき 1 インスタンスを作る。stack の処理中に育つ状態（skip したブランチ、merge 済みで外したブランチ）をフィールドに持つ。`gh api` を呼ぶ関数群は、状態が無いので module の関数のまま残す。

**Tech Stack:** Ruby（Spinel が受け付けるサブセット）、Spinel 2026.12.22.1 (955e161b)

**Spec:** 独立した設計書はない。この文書の「設計」が唯一の正である。

## Global Constraints

- Task 2 で変えてよい `test/*.expected` は `test/git-stack.rbs.expected` だけ。
- メッセージの文言と、git と `gh api` を呼ぶ順序を変えない。
- untyped の `RATCHET` は 0 のままにする。
- クラスから module のメソッドを呼ぶ時は `GitStack.` を付ける。クラスのメソッドに、module のメソッドと同じ名前を付けない（#66）。
- 理由を書いたコメントは、説明対象のコードと一緒に移す。

## Review Focus

今の `github_take_in!` を 12 通りに壊したところ、既存のテストで落ちたのは 2 通りだけだった。移す前に、Task 1 で次の経路を固定する。

- ローカルの変更や未追跡ファイルを、remote の内容で上書きしない。
- 動かせないブランチの上にあるブランチも skip する。
- merge 済みのブランチが続いても、残ったブランチの親が正しくなる。
- fetch の失敗を成功と報告しない。

## 設計

### `GithubIntake`（`lib/git_stack/github_intake.rb`）

```ruby
GithubIntake.new(root, trunks, topology, held, onto, home)
#take_in!(fetched) -> String                      # skip したブランチ。1 行に 1 つ

# 以下は take_in! の段階
#take_in_branch!(branch) -> nil                   # 1 ブランチ分の手順
#parent_now(branch) -> String                     # 外したブランチを飛ばした、今の親
#skip!(branch, why) -> nil                        # 警告し、上のブランチも止まるように記録する
#leave_stack!(branch, parent, number) -> nil      # merge 済みを外し、子を親へ繋ぐ
#follow_remote!(branch, tip) -> String            # remote の先端へ動かす。"" か、動かせない理由
#move_ref!(branch, sha, old) -> String            # 今の move_branch!
#record_tip(branch, parent, tip) -> nil           # stackPushed と base を記録する
```

- 3 か所に重複している「警告、`blocked`、`skipped`」の記録は `skip!` にまとめる。文言はどれも `warning: skipping '<branch>': <理由>` の形なので、出力は変わらない。
- `gh api` で owner を調べるのは、fetch に成功した後のままにする。`initialize` では呼ばない。

### Spinel で型を保つ書き方

計測した結果、次の 2 つを守らないと untyped が 10 件まで増える。

- `@moved_to` に入れる値と、取り出した値には `.to_s` を付ける。付けないと、`parent` と互いに推論が回って広がる。
- `@blocked` の値は `true` ではなく skip の理由（String）にする。`true` を入れるとハッシュの値が untyped になる。

---

### Task 1: 取り込みの挙動をテストで固定する

**Files:**
- Modify: `test/github_sync_test.rb`、`test/github_sync_test.rb.expected`

- [ ] **Step 1: 次のシナリオを足す**

| シナリオ | 確かめる事 |
|---|---|
| remote を fetch できない | stack 全体を skip し、失敗で終わる |
| remote に無いブランチがある | 警告して残し、その上のブランチは続ける |
| remote の先端が、手元の commit を含む | push した記録と違っていても取り込む |
| 別の worktree に未コミットの変更がある | そのブランチと上のブランチを skip し、変更は残る |
| 今いるブランチを動かす | 作業ツリーも一緒に動き、差分が残らない |
| remote の新しいファイルと同名の未追跡ファイルがある | skip し、手元のファイルは残る |
| 2 つ続けて merge されている | 両方外し、残りを trunk の子にする |
| trunk が先に進んでいる | base に merge-base を記録する |
| 親が存在しない | trunk の子にする |

  未追跡ファイルのシナリオは、git のメッセージと SHA が出力に入るので、`run` ではなく `gsq` で実行し、ファイルの中身だけを記録する。`setup` の中でファイルに書く時は `(echo … > file)` と括弧で囲む。囲まないと、末尾に付く `>/dev/null` に負ける。

- [ ] **Step 2: 壊したコピーで落ちる事を確かめる**

  12 通りのうち 11 通りが落ちる事。残る 1 つ（実行中に別のプロセスが ref を動かした場合）は、安定して再現できないのでテストにしない。

- [ ] **Step 3: コンパイルしたバイナリでも同じ出力になる事を確かめ、コミットする**

  `test: pin how sync takes in a github stack`

### Task 2: `GithubIntake` を作る

**Files:**
- Create: `lib/git_stack/github_intake.rb`
- Modify: `lib/git_stack/github.rb`、`lib/git_stack/restack.rb`、`bin/git-stack.rb`、`test/git-stack.rbs.expected`

**Interfaces:**
- Produces: 上の設計の `GithubIntake`。`github_take_in!` と `move_branch!` は無くなる。

- [ ] **Step 1: クラスを作り、`run_stack_rebase` の呼び出しを替える**

- [ ] **Step 2: 型を確かめ、golden を更新する**

  期待: 差分は、消えた 2 メソッドと `class GitStack::GithubIntake` の追加だけ。`@blocked` と `@moved_to` は `Hash[String, String]`、untyped は 0。

- [ ] **Step 3: git と `gh api` の呼び出しが、順序も回数も `main` と同じ事を確かめる**

- [ ] **Step 4: CI と同じ確認をし、コミットする**

  CRuby のスナップショット、`spin test`、バイナリの fixture、`spinel-doctor` の 2 種類。コミット: `refactor: take in a github stack through GithubIntake`

- [ ] **Step 5: ユーザーの確認を得てから push し、PR を作る**

## この PR でしないこと

- `gh_api`、`github_pr!`、`github_stack!`、`github_register!` のクラス化。
- マージ済みの判定のクラス化。次の PR にする。
- `StackRestacker` との共通化。skip の記録は似ているが、取り込みと replay では止まる条件が違う。
