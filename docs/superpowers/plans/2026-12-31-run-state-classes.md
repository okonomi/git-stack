# 実行中の状態のクラス化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 関数の間を持ち回っている実行中の状態を 4 つのクラスにする。挙動と出力は変えない。

**Architecture:** 4 つの PR に分け、前の PR のブランチの上に次を積む。マージは待たない。

**Tech Stack:** Ruby（Spinel が受け付けるサブセット）、Spinel 2026.12.22.1 (955e161b)

**Spec:** 独立した設計書はない。この文書の「設計」が唯一の正である。

## Global Constraints

- メッセージの文言、終了コード、git と gh を呼ぶ順序と回数を変えない。
- リファクタリングのコミットで変えてよい `test/*.expected` は `test/git-stack.rbs.expected` だけ。
- untyped の `RATCHET` は 0 のままにする。
- 見つけた不具合や改善案は直さずに報告し、別の PR にする。例外はコメントの修正だけ。
- 理由を書いたコメントは、説明対象のコードと一緒に移す。
- クラスの名前はファイル名に合わせ、1 ファイルに 1 クラスとする（`test/names_test.rb`）。

## 対象にしないもの

- git config を読み書きする関数。値を持たないので状態ではない。`Branch` クラス（#66）の話に戻る。
- 飛ばしたブランチの文字列 `skipped`。つないで最後に表示するだけである。
- `init`、`plant`、`fell` が使う、trunk の一覧を書き換える関数。
- `Sync` の `@roots` と `@replayed`。`Sync` だけが使う。

## 設計

### `Trunks`

```ruby
Trunks.load                  # 今の trunk_branches。無ければ検出して記録する
#names -> Array[String]      # 設定の順
#member?(branch) -> bool     # 今の is_trunk?。include? は Spinel で untyped に広がる
#containing(branch) -> String  # 今の containing_trunk
```

- `Topology` が `Trunks` を持ち、`topology.trunks` で返す。`trunks` と `topology` の両方を渡している所は、`topology` だけにする。
- 設定を編集する側（`configured_trunks`、`set_trunks`、`live_trunks` など）は、配列を扱う関数のまま残す。

### `Fetches`

```ruby
Fetches.new
#fetch_trunks(rows)          # 今の fetch_trunk_remotes。失敗しても警告して続ける
#fetch_once(remote) -> bool  # この実行で fetch 済みなら、その結果を返すだけ
```

### `AnchorMemberships`

```ruby
AnchorMemberships.load               # 今の anchor_memberships
#anchor_of(branch) -> String         # 無ければ空
#stacks_on(anchor, topology)         # 今の anchor_stacks
#branches_on(anchor)                 # unanchor が記録を消す相手。消えたブランチも含む
```

### `Workspace`

```ruby
Workspace.new(topology, worktrees, trunk_refs, home)
#reload(home) -> Workspace   # topology だけを読み直した新しいもの。自分は変えない
#path_of(branch) -> String   # branch が checkout されているフォルダ。無ければ空

Restacker.new(workspace, heal_orphans, verb)
GithubIntake.new(root, workspace)
MergedBranches.new(workspace)
```

- `sync` は `topology` だけで対象を決めて fetch し、その後で `Workspace` を作る。
- `path_of` は、`Sync#follow_anchor` と `GithubIntake#move_ref!` にある同じ式をまとめたもの。

## PR ごとの手順

各 PR で次を行う。

- [ ] 移す前のコードをわざと壊し、テストが気づかない所があれば、先にテストを足す（別のコミット）
- [ ] コードを移し、`spinel --emit-rbs` の golden を作り直して untyped が 0 であることを確かめる
- [ ] CI と同じ検査を手元で流し、変更前と git の呼び出しを照合する
- [ ] 別のエージェント 1 つに読み取り専用でレビューしてもらい、指摘を反映する
- [ ] push して PR を作り、CI を確かめる

順序: 1. `Trunks`、2. `Fetches`、3. `AnchorMemberships`、4. `Workspace`
