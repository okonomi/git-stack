# 直下の関数をクラスに移す

**Goal:** `GitStack` 直下のモジュール関数115個を、責務ごとのクラスに移し、直下を0個にする。

**Architecture:** 状態を持たない関数なので、クラスメソッドにする（`Git.out(...)`）。`Branch` オブジェクトにはしない（#66: ブランチの配列が `untyped` に広がる）。1つのクラスのインスタンスからだけ呼ばれる関数は、そのクラスの private メソッドにする。ただし GitHub や push のように、扱う対象のクラスがあるものはそちらに置く。クラスメソッドの補助は、既存の `Worktrees.other_checkouts` と同じく公開のままにする。

## 守ること

- 動作、表示、終了コード、git と gh の呼び出しの順番と回数を変えない。
- `untyped` は0のまま。1ファイルに1クラスで、名前はファイル名と一致させる（`test/names_test.rb`）。
- クラス名と重なる語は関数名から落とす（`git_out` → `Git.out`）。
- `Commands::Command` の短い名前（`die`、`info`、色）は残す。

## PR（積む。マージは待たない）

| PR | クラス | 移動元 |
|---|---|---|
| 1 | `Output`、`Rows` | output、ahead_behind、trunks |
| 2 | `Git`、`Head`、`Branches` | git、metadata、finish、trunks |
| 3 | `StackConfig`、`Anchors`、`Trunks`、`TrunkRefs` | metadata、anchors、sync_mode、push、merged、trunks |
| 4 | `AheadBehind`、`Github`、`Push`、`Operands`、`ParentNote`、`Worktrees`、`Restacker`、`MergedBranches`、`Scope` | 残り全部。直下が0個であることを `names_test.rb` で確かめる |

## PRごとの手順

1. 構文木（Prism）で定義と呼び出しを書き換え、コメントの名前も合わせる。
2. RBS を出し直し、名前と置き場所のほかに型の差が無いことを見る。
3. CI 相当の検査、関係するテストの git 呼び出しの照合、レビュー1回。
4. push して PR を作る。マージは okonomi が行う。
