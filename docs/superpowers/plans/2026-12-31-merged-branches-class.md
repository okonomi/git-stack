# マージ済みブランチの判定のクラス化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `trunks, topology, onto` を持ち回る 4 つの関数を `MergedBranches` クラスにまとめる。挙動と出力は変えない。

**Architecture:** 「どのブランチが trunk に入ったか」を、1 つの topology に対して答えるクラスにする。1 ブランチだけを見る判定（`own_base`、`landed_part`）は、状態が無いので module の関数のまま残す。

**Tech Stack:** Ruby（Spinel が受け付けるサブセット）、Spinel 2026.12.22.1 (955e161b)

**Spec:** 独立した設計書はない。この文書の「設計」が唯一の正である。

## Global Constraints

- Task 2 と 3 で変えてよい `test/*.expected` は `test/git-stack.rbs.expected` だけ。
- メッセージの文言と、git を呼ぶ順序を変えない。
- untyped の `RATCHET` は 0 のままにする。
- クラスから module のメソッドを呼ぶ時は `GitStack.` を付ける。クラスのメソッドに、module のメソッドと同じ名前を付けない（#66）。
- 理由を書いたコメントは、説明対象のコードと一緒に移す。

## Review Focus

今のコードを 15 通りに壊したところ、関係する 9 つのテストファイルで落ちたのは 3 通りだけだった。移す前に、Task 1 で次の経路を固定する。

- まだ trunk に無い commit を持つブランチを、マージ済みとして外さない。
- 複数の trunk がある時、記録された trunk で判定する。
- 親が存在しないブランチを外した時、子を存在しない親へ繋がない。
- `stack.trunkUpstream` が有効な時、手元の trunk ではなく remote の trunk と比べる。

## 設計

### `MergedBranches`（`lib/git_stack/merged_branches.rb`）

```ruby
MergedBranches.new(trunks, topology, onto)
#landed(roots) -> Hash[String, String]     # 今の landed_branches
#landing_trunk(branch) -> String?
#drop!(roots) -> Hash[String, String]      # 今の drop_merged!。外したブランチ -> 移り先
#note_finished(roots) -> nil
```

- `StackRestacker` と同じく、作った後は書き換えない。`topology` を読み直したら新しく作る。`run_stack_rebase` では、`drop!` 用と、その後の `note_finished` 用に 1 つずつ作る。
- `cmd_drop` は `landed([branch]).key?(branch)` を使う。

### `merged.rb` に残すもの

`own_base`、`landed_part`、`reparent_past!`（`anchor` と `drop` も使う）、`surviving_roots`（2 つの topology を比べる）、`prune_merged!`。

---

### Task 1: 判定の挙動をテストで固定する

**Files:**
- Modify: `test/merged_test.rb`、`test/merged_test.rb.expected`

- [ ] **Step 1: 次のシナリオを足す**

| シナリオ | 確かめる事 |
|---|---|
| 子を切った後に commit を足した親。子だけがマージ済み | 親は外さず、足した commit も残る |
| まだ commit が無いブランチ。その子がマージ済み | 外さない |
| trunk に追いつかせた standby ブランチ。その子がマージ済み | 外さない |
| `main` と `develop` が同じ位置にあり、stack は `develop` の上 | `develop` で判定する |
| 親が存在しないブランチが `develop` にマージ済み | 外し、子は `develop` の子にする |
| anchor の stack で `sync --prune` | 消したブランチから anchor へ移る |
| `trunkUpstream` が有効で、remote の trunk だけにマージ済み | 外す |
| 同じ設定で、commit が無く upstream も消えたブランチ | remote の trunk と比べて案内を出す |
| upstream が消えただけのブランチと trunk | 案内を出さない |
| `sync` が外したブランチの upstream も消えている | 外した後の stack を見て、案内は出さない |
| push した事が無く、commit も無いブランチ | 案内を出さない |
| 手元の trunk だけにある commit が、remote の trunk に別の commit で入っている | trunk を外さず、消さない |

- [ ] **Step 2: 壊したコピーで、狙ったシナリオが落ちる事を確かめる**

  差分の位置まで見る。15 通りのうち 14 通りが落ちる事。残る 1 つ（存在しないブランチを飛ばす条件を外す）は、余分な git の呼び出しが増えるだけで結果が変わらない。

- [ ] **Step 3: コンパイルしたバイナリでも同じ出力になる事を確かめ、コミットする**

  `test: pin which branches sync takes for merged`

### Task 2: `MergedBranches` を作る

**Files:**
- Create: `lib/git_stack/merged_branches.rb`
- Modify: `lib/git_stack/merged.rb`、`lib/git_stack/restack.rb`、`lib/git_stack/commands/drop.rb`、`bin/git-stack.rb`、`test/git-stack.rbs.expected`

- [ ] **Step 1: 4 つの関数を移し、呼び出し元を替える**

- [ ] **Step 2: 型を確かめ、golden を更新する**

  期待: 差分は、消えた 4 メソッドと `class GitStack::MergedBranches` の追加だけ。untyped は 0。

- [ ] **Step 3: git の呼び出しが、順序も回数も `main` と同じ事を確かめる**

- [ ] **Step 4: CI と同じ確認をし、コミットする**

  CRuby のスナップショット、`spin test`、バイナリの fixture、`spinel-doctor` の 2 種類。コミット: `refactor: find merged branches through MergedBranches`

### Task 3: `scope_anchor` を `StackScope` の隣へ移す

**Files:**
- Modify: `lib/git_stack/restack.rb`、`lib/git_stack/scope.rb`、`test/git-stack.rbs.expected`

#140 のレビューで見送った指摘。使うのは `StackScope.for_sync` だけなので、同じファイルに置く。

- [ ] **Step 1: module の関数のまま、`scope.rb` の `StackScope` の後へ移す**

- [ ] **Step 2: golden の差分が並び順だけである事を確かめ、Task 2 Step 4 の確認をもう一度し、コミットする**

  `refactor: keep scope_anchor beside StackScope`

- [ ] **Step 3: ユーザーの確認を得てから push し、PR を作る**

## この PR でしないこと

- 判定そのもの（`landed_part`）の変更。
- これ以上のクラス化。`git`、`output`、`push`、`metadata` には持ち回る状態が無い。
