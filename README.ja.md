# git-stack

[English](README.md) | 日本語

素のgitだけで、積み重ねたブランチ (stacked branches) を管理するツールです。サーバーもデータベースも使わず、必要なのは `git` と `ruby` だけです。

積み重ねたブランチはstacked diffsとも呼ばれます。これを使うと、大きな変更を、順に依存する小さなブランチの列に分けられます。

```
main ─▶ feature-a ─▶ feature-b ─▶ feature-c
```

各ブランチは1つ下のブランチの上に作られます。下のほうのブランチを直すと、その上にあるブランチをすべて積み直す必要があります。`git-stack` は各ブランチの親を記録しておき、この積み直しを代わりに行います。

この文書は [英語版のREADME](README.md) の翻訳です。内容が食い違う場合は、英語版が正しいものとします。

## 用語

| 用語 | 意味 |
| --- | --- |
| スタック | 親子関係でつながった、ひとまとまりのブランチ |
| トランク (trunk) | スタックの土台になる、`main` や `develop` のような長く使うブランチ |
| 親 (parent) | あるブランチのすぐ下にあるブランチ |
| ベース (base) | ブランチを積んだ時点で、親が指していたコミット |
| 積み直し (restack) | ブランチのコミットを、親の最新の位置の上にrebaseすること |
| アンカー (anchor) | worktree用のツールが作るブランチで、その上にスタックを作っていくもの |

## インストール

`git-stack` は小さなRubyプログラムです。`bin/git-stack.rb` がエントリーポイントで、残りを `lib/` から読み込みます。処理はすべて `system()` とバッククォートで `git` を呼び出して行うので、`git` とRubyのほかに必要なものはありません。

### Homebrew

このリポジトリは、それ自体がHomebrewのtapを兼ねていて、formulaは `Formula/git-stack.rb` にあります。リポジトリ名が `homebrew-git-stack` ではないので、URLを明示してtapします。

```sh
brew tap okonomi/git-stack https://github.com/okonomi/git-stack
brew install git-stack
git stack help
```

タグを付けたリリースはまだないので、formulaは `main` の先端からビルドします。後述のSpinelで単独のネイティブバイナリにコンパイルするため、インストールした `git-stack` の実行にRubyは要りません。実行時に必要なのは `git` だけです。

Spinelはパッケージとして配布されていないので、このtapにSpinelのformula (`Formula/spinel.rb`) も入れてあります。`git-stack` のビルド時の依存として、固定したリビジョンのソースからビルドされます。そのため、初回の `brew install` には少し時間がかかります。

### Rubyスクリプト

`PATH` の通ったディレクトリに `git-` で始まる名前でリンクを置くと、gitが `git stack` というサブコマンドとして認識します。

```sh
ln -sf "$PWD/bin/git-stack.rb" /usr/local/bin/git-stack
git stack help
```

リンクはチェックアウトの中のスクリプトを実行するので、チェックアウトは消さずに残してください。`bin/git-stack.rb` だけをコピーしても、`lib/` がないので動きません。

チェックアウトの中で `ruby bin/git-stack.rb ...` と直接実行することもできます。

### ネイティブバイナリ (Spinel)

このプログラムは、Matzが開発しているRubyの事前コンパイラ [Spinel](https://github.com/matz/spinel) が受け付ける範囲のRubyで書かれています。リポジトリは `spin.toml` を持つSpinelのプロジェクトなので、付属の `spin` コマンドで単独の実行ファイルにコンパイルできます。実行時にRubyは要りません。

```sh
spin build                       # -> build/bin/git-stack (ネイティブバイナリ)
install -m 0755 build/bin/git-stack /usr/local/bin/git-stack
git stack help

# PATHへの配置をspinに任せる場合:
spin install                     # ~/.local/bin にコピーする
```

## 使い方の流れ

```sh
git checkout main

git stack create feature-a      # main -> feature-a。今はfeature-aにいる
# ... 編集してコミット ...

git stack create feature-b      # feature-a -> feature-b。今はfeature-bにいる
# ... 編集してコミット ...

git stack tree
#   main (trunk)
#     feature-a (1 commit(s))
#     * feature-b (1 commit(s))

# 下のブランチでレビューの指摘に対応する:
git stack down                  # feature-aに戻る
# ... amendやコミットの追加 ...

git stack restack               # 新しいfeature-aの上にfeature-bを積み直す
git stack up                    # feature-bに上がる
```

親の名前を指定すると、そのブランチをチェックアウトせずに、その上へ積めます。detached HEADの時や、別のworktreeが使っていてgitがチェックアウトを拒否する時に便利です。

```sh
git stack create feature-c main # main -> feature-c。どこにいても使える
```

親には任意のブランチ、トランク、アンカーを指定できます。トランクを指定した場合の扱いは `restack` と同じです。`stack.trunkUpstream` が有効なら、新しいブランチは最後にfetchした時点の `origin/main` から始まります。

### 既存のブランチを取り込む

すでにあるブランチをスタックに入れるには、次のようにします。

```sh
git checkout my-existing-branch
git stack track main            # 親にはほかのブランチも指定できる
```

## コマンド

| コマンド | 説明 |
| --- | --- |
| `git stack init [branch...]` | トランクを設定する。引数がなければ自動検出する |
| `git stack plant [branch...]` | 今のトランクを残したまま、ブランチをトランクに加える。引数がなければトランクの一覧を表示する |
| `git stack fell [branch...]` | ブランチをトランクから外す。ブランチ自体は残る。引数がなければトランクの一覧を表示する |
| `git stack anchor [branch...]` | ブランチをアンカーとして登録する。引数がなければアンカーの一覧を表示する。[アンカー](#アンカー) を参照 |
| `git stack unanchor [branch...]` | アンカーの登録を外す。その上のスタックはトランクの上に残る |
| `git stack create <name> [parent]` | `[parent]` の上に `<name>` を作る。省略すると今のブランチの上に作る。別名は `b` と `branch` |
| `git stack tree` | スタックを木の形で表示する。別名は `ls` と `list` |
| `git stack up [child]` | 今のブランチの上に積まれたブランチに切り替える |
| `git stack down` | 今のブランチの親に切り替える |
| `git stack parent [branch]` | 今のブランチの親を表示する。引数があれば親を設定する |
| `git stack track [parent]` | 今のブランチを `[parent]` の上にあるものとして追跡する。省略するとトランクの上とする |
| `git stack untrack` | 今のブランチの追跡をやめる |
| `git stack drop [branch]` | ブランチをスタックから抜き、その子を親につなぎ直す。省略すると今のブランチを抜く。`--delete` を付けるとブランチも削除する |
| `git stack restack` | スタック全体をrebaseし、各ブランチを親の上に載せ直す |
| `git stack sync [--all] [--prune]` | トランクにマージ済みのブランチを外し、今のスタックを積み直す。親が削除されたブランチは、リポジトリのどこにあってもトランクに付け替える。`--prune` を付けると、マージ済みのブランチも削除する。アンカーでの動作は [アンカーでの `sync`](#アンカーでの-sync) を参照 |
| `git stack mode [local\|github]` | 今のスタックの同期モードを表示または設定する。[同期モード](#同期モード) を参照 |
| `git stack submit` | 今のスタックの全ブランチを、親から順に `--force-with-lease` でpushする。[push](#push) を参照 |
| `git stack merge` | 今のブランチと、それより下のプルリクエストのマージをGitHubに依頼し、すぐに戻る。githubモード専用 |
| `git stack version` | git-stackのバージョンと、ビルドに使ったSpinelのリビジョンを表示する |
| `git stack help` | 組み込みのヘルプを表示する |

## ブランチがマージされたら

ブランチがマージされたら、`sync` がスタックから外します。その上に積んであったブランチは1つ下の親に移り、まだ取り込まれていないコミットだけが積み直されます。

```sh
git checkout main && git pull && git checkout feature-b

git stack sync
# 'feature-a': already in 'main'; dropped it from the stack
# the branches are kept; delete them with: git branch -D 'feature-a'
```

マージ済みとみなすのは、自分のコミットを持ち、その変更内容がすでにトランクに入っているブランチです。マージコミット、rebase merge、squash mergeのどれでも判定できます。判定はgitだけで行い、プルリクエストは調べません。

トランクの同じ行がその後さらに変わっていると、squash mergeを見落とすことがあります。その場合、rebaseがコンフリクトで止まります。取り込み済みのコミットごとに `git rebase --skip` を実行し、もう一度 `sync` を実行してください。

`--prune` を付けない限り、ブランチ自体は残ります。間違って外されたブランチは `git stack track` で戻せます。

### `drop` でブランチを外す

ブランチを1つだけ自分で外すには `drop` を使います。その上に積んであったブランチを親につなぎ直し、積み直します。外すブランチがまだ存在するうちに行うので、正確につなぎ直せます。

```sh
git checkout main && git pull

git stack drop feature-a        # feature-bをmainに付け替えて積み直す
git branch -d feature-a         # 必要がなくなったら、マージ済みのブランチを削除する
                                # (または git stack drop feature-a --delete)
```

`drop` が変えるのはスタックの親子関係だけです。`--delete` を付けない限りブランチのrefは削除しないので、破壊的な操作は必ず自分で指示することになります。

外したブランチ自身のコミットがどうなるかは、取り込み済みかどうかで変わります。マージ済みのブランチのコミットは子に引き継がれません。マージされていないブランチのコミットは子に引き継がれ、子の一部になります。

順番は重要です。削除する前につなぎ直すからこそ、`drop` は子を本来の祖父母に付け替えられます。`main → feature-a → feature-b → feature-c` から `feature-b` を外すと、`feature-c` は `feature-a` につながります。`feature-b` に記録された親を、`drop` の時点でまだ読めるためです。

```sh
git stack drop feature-b        # feature-cの親がfeature-aになる
```

似たコマンドとの違いは次のとおりです。

- `git stack untrack` は子を付け替えないので、子は親を失います。
- `git stack sync` は、親が削除された後の修復です。祖父母へのつながりはもう失われているので、つなぎ直す先は必ずトランクになります。

### 親を失ったブランチを `sync` で直す

プルリクエストのマージでブランチが自動的に削除された場合など、スタックの途中のブランチがすでに消えている時は、`sync` で修復します。

```sh
git checkout main && git pull
git branch -d feature-a         # マージ後、先に削除してしまった

git stack sync                  # 親を失ったfeature-bをmainに付け替える
```

`sync` は、今いるスタックに限らず、リポジトリ内の親を失ったブランチをすべて修復します。`git stack tree` が親を失ったブランチの横に `sync` の実行を勧めている時は、チェックアウトし直さなくても、その場で実行すれば直ります。

## `tree` の見方

`git stack tree` は、親からずれたブランチに印を付けます。

```
  main (trunk)
    feature-a (2 commit(s))
      feature-b (needs restack: 1 behind)
```

親の追跡をやめた場合や、親がマージされて削除された場合、そのスタックは表示から消えず、独立した根として理由付きで描かれます。字下げはトランクの直接の子と同じです。`restack` がトランクではなく、記録された親 (この例では `feature-a`) の上に積み直すことは、行の注記で分かります。

```
  main (trunk)
    feature-b (1 commit(s)) (parent 'feature-a' is untracked)
      feature-c (1 commit(s))
```

トランクが2つ以上ある時は、履歴が実際に載っているトランクの下に描かれます。`git stack up` で選択肢に出るのも同じトランクからです。`develop` の上に作ったスタックが `main` のものとして描かれることはありません。

## 積み直しでのコンフリクト

rebaseがコンフリクトすると、`restack`、`sync`、`drop` は、`git rebase` と同じく、rebaseの途中の状態で止まります。解決してから、もう一度コマンドを実行してください。

```sh
# git statusに出るファイルを直し、git addする
git rebase --continue
git checkout <元いたブランチ> && git stack restack   # 残りを積み直す
```

再開専用のコマンドはありません。実行するたびに、今のブランチの状態から残りの作業を割り出すので、積み直しの済んだブランチにもう一度触ることはありません。`git rebase --abort` を実行すると、コンフリクトしたブランチは元の位置に戻ります。その下のブランチは積み直されたままです。

別のworktreeが使っているブランチでコンフリクトした場合は、rebaseを中止します。そこで誰かが作業しているかもしれないためです。実行すべきコマンドはメッセージに表示されます。

今のworktreeでrebaseするブランチがある時、追跡中のファイルにコミットしていない変更があると、`restack`、`sync`、`drop` は何も動かさずに止まります。`rebase.autoStash` を設定していても同じです。autoStashでは最初に積み直したブランチの上に変更が戻されてしまうためです。ほかの理由でgitが拒否した時は、gitのメッセージをそのまま表示します。

## 仕組み

各ブランチについて、親と、そのブランチを積んだ時点で親が指していたコミットの2つを、リポジトリのgit configに記録します。このコミットをベースと呼びます。

```
branch.<name>.stackParent = <親ブランチ>
branch.<name>.stackBase   = <sha>
```

ベースはそのブランチ自身のコミットがどこから始まるかを示します。`restack` は `git rebase --onto <parent> <base>` を使い、そのブランチ自身のコミットだけを積み直します。

このおかげで、親がトランクにsquash mergeされて削除された後でも、スタックを保てます。単純な `git rebase` では、マージ済みの親のコミットをもう一度適用しようとしてコンフリクトします。squashするとpatch-idが一致しなくなり、gitが重複を取り除けないためです。`--onto` なら、記録したベースより上のコミットだけを積み直します。

次の場合、`restack` は通常の `git rebase <parent>` を実行します。

- 使えるベースがない。この機能より前に作ったブランチや、記録したコミットが履歴に残っていないブランチが当てはまる
- ベースがブランチと親のmerge-baseと同じか、それより下にある

通常のrebaseなら、親がすでに持っているパッチのコミットをgitが取り除きます。親をgit-stackの外でrebaseした後、ブランチの下に残った古いコピーなどがこれに当たります。

すべてのスタックの一番下には `main` や `master` のようなトランクがあり、`stack.trunk` に記録します。情報はすべてgit configにあるので、コミットが必要な状態ファイルも、同期が必要なものもありません。

## トランク

### 複数のトランク

長く使うベースブランチが2つ以上ある開発の流れもあります。例えばgit-flowでは `main` と `develop` の両方を使います。`stack.trunk` は複数の値を持てるgit configのキーなので、トランクをいくつか登録し、好きなほうにブランチを積めます。

```sh
git stack init main develop     # 両方をトランクにする
git stack init                  # -> trunk(s): main, develop
```

各トランクは `git stack tree` で根として表示されます。`restack` と `sync` はスタックを下へたどり、どれかのトランクに着いた所で止まります。

`init` は一覧の全体を書き換えます。1つずつ増減する時は `plant` と `fell` を使います。残す名前を打ち直す必要がなく、書き忘れた名前が気付かないうちに消えることもありません。

```sh
git stack plant develop         # -> planted develop; trunk(s): main, develop
git stack fell develop          # -> felled develop; trunk(s): main
git stack plant                 # 引数なし -> trunk(s): main
```

どちらもブランチのrefには触りません。`fell` はトランクの登録を外すだけで、ブランチは残します。`drop` が、外したブランチを残すのと同じです。登録を外したトランクに積んであったブランチは、記録された親をそのまま持ち続けます。親を失うブランチは出ず、`restack` は引き続きその上に積み直します。ただし、登録を外したブランチは追跡の対象外になるので、`git stack track` でスタックに戻すまで、`tree` はそのスタックを独立した根として描きます。

引数なしの `plant` と `fell` は一覧を表示するだけです。`init` と違って何も登録しないので、見ただけで次のコマンドの動作が変わることはありません。

`plant` はトランクを自動検出しません。一覧が空でも、設定されている内容にそのまま追加します。新しいリポジトリでの `plant my-base` は `init my-base` と同じ意味になります。追加した名前は末尾に入り、先頭のトランクが主トランクのままなので、リポジトリがすでに頼っている優先順位は変わりません。

最後のトランクの登録も外せます。キーが消えて `init` 前の状態に戻るので、次のコマンドは自動検出を行います。`fell` は、どのブランチが検出されるかを表示します。

```sh
git stack fell main    # -> no trunk left -- the next command will auto-detect main
```

自動検出されたトランクは登録されたトランクとは別物です。自動検出がまた選ぶトランクの登録を外しても、同じトランクに戻るだけです。リポジトリの土台にするブランチを変えるには、使いたいブランチを登録します。

```sh
git stack init my-base          # my-baseがトランクになる
```

同じ理由で、自動検出されただけのトランクに対する `fell` は拒否されます。外す登録がなく、何も変えずに成功したと報告することになるためです。登録済みか自動検出かは引数なしの `git stack plant` で見分けられます。

```
trunk(s): main, develop                     # 登録済み
trunk(s): main (auto-detected, not registered)
```

トランク同士は対等です。そのため、たどる先が決まっていない状態でトランクが必要な次のコマンドは、ブランチ自身の履歴が載っているトランクを選びます。`develop` の上に作ったスタックは `develop` に残ります。

- 引数なしの `git stack track`
- 親がマージされて削除されたブランチを付け替える `git stack sync`
- トランクのすぐ上にあったブランチの子をつなぎ直す `git stack drop`
- 追跡していないブランチでの `git stack down` と `git stack parent`

最初に登録したトランクが主トランクです。2つのトランクが同じコミットを指している時など、履歴では区別できない場合に選ばれます。`sync` は設定だけでなくブランチも書き換えるので、選んだトランクの名前を表示します。

登録したトランクの名前が後で変わったり、ブランチが削除されたりした場合は、次のコマンドが一覧から外し、そのことを表示します。ブランチのない名前にはrebaseできず、残しておくと `sync` がそれをブランチの親として記録してしまうためです。`git stack fell <name>` で自分から外すこともできます。この方法なら、代わりのトランクを指定する必要がありません。

登録したトランクが1つも残っていなければ、git-stackはもう一度自動検出します。`master` を `main` に改名した場合は、そのまま動きます。検出できるものがない場合だけ、`git stack init <branch>` の実行を求めます。

### トランクの上流に積み直す

親がトランクのブランチは、既定ではローカルのトランクの上に積み直されます。最新の `main` に追従するには、先に `git checkout main && git pull` が必要です。worktreeを使っていると、これができないことがよくあります。`main` が別のworktreeでチェックアウトされたままになり、こちらからの更新をgitが拒否するためです。

```sh
git config stack.trunkUpstream true
```

この設定にすると、そうしたブランチは `origin/main` のようなトランクの上流の上に積み直され、`tree` も同じ上流との差を測ります。`git stack sync` は最初にそのリモートをfetchします。どのworktreeからでも、`sync` を1回実行すればリモートのトランクに追従できます。`restack` と `drop` は最後にfetchした時点の上流を使い、自分ではfetchしません。

- `stackParent` に入る名前は `main` のようなトランクのままです。変わるのは、その名前が指すrefだけです。`git stack tree` は `main (trunk, restacks onto origin/main)` と表示します。
- 上流のないトランクはローカルのブランチを使います。リモートのないリポジトリのトランクはすべてこれに当たります。上流をまだfetchしていないトランクも、警告を出したうえでローカルのブランチを使います。
- オフラインなどでfetchに失敗すると、`sync` は警告を出し、最後にfetchした時点の上流を使います。
- まだpushしていない、ローカルのトランクだけにあるコミットは、スタックの土台に含まれなくなります。

既存の環境での積み直し先が変わり、`sync` がネットワークを使うようになるので、既定では無効です。

githubモードのスタックは例外です。GitHub上のトランクにマージされるので、`stack.trunkUpstream` が未設定なら、`git stack mode github` が `true` に設定します。この設定はリポジトリ全体に適用されます。明示的に `false` にしてある場合は、警告を出してそのままにします。`stack.defaultSync = github` の時は未設定の `stack.trunkUpstream` を `true` とみなします。詳しくは [同期モード](#同期モード) を見てください。

## push

`git stack submit` は、今のスタックの全ブランチを、親から順にリモートの同じ名前へpushします。プルリクエストは作りません。`gh` やWebで、それぞれ1つ下のブランチをベースにして作ってください。

```sh
git stack submit
# submitting stack rooted at feature-a
# pushed feature-a to origin (new branch)
# pushed feature-b to origin (new branch)
# done.
```

push先のリモートは、gitがそのブランチについて選ぶものと同じです。`branch.<name>.pushRemote`、`remote.pushDefault`、`branch.<name>.remote` の順に調べます。どれもなければ `origin` を使い、`origin` もなければリポジトリにただ1つあるリモートを使います。上流のないブランチには上流を設定します。

積み直すと履歴が書き換わるので、pushは強制になります。ただし、リモートの状態を確かめずに上書きすることはありません。

- pushするたびに、そのSHAを `branch.<name>.stackPushed` に記録します。次のpushには `--force-with-lease=refs/heads/<name>:<記録したSHA>` を付けます。その間に他の人がpushしていれば、pushは失敗します。
- git-stackがまだpushしたことのないブランチは、リモート追跡refと比べ、`--force-if-includes` も付けます。fetchしただけで取り込んでいないコミットも上書きしません。

この確認に失敗したブランチはpushされません。`submit` は警告を出し、残りのブランチはpushしたうえで、失敗したブランチの名前を表示して0以外の終了コードで終わります。fetchして内容を確かめ、必要なら取り込んでから、もう一度 `submit` を実行してください。

## 同期モード

スタックごとに同期モード (sync-mode) があります。既定の `local` では、プルリクエストは利用者が自分で管理します。`github` では、GitHub上のプルリクエストのスタックとも同期します。

```sh
git stack mode            # -> local
git stack mode github     # -> stack rooted at feature-a is now github
git config stack.defaultSync github   # モードを設定していないスタックの既定値
```

モードはスタックの全ブランチの `branch.<name>.stackSync` に記録され、`create` が新しいブランチにも引き継ぎます。マージ済みの一番下のブランチを削除しても、残りは同じモードのままです。`tree` は、githubモードのスタックの根に `[github]` と表示します。

GitHubのスタックと同じく、githubモードのスタックは一直線でなければなりません。枝分かれしたスタックでは `mode github` が拒否され、githubモードのスタックを枝分かれさせる `create`、`track`、`parent` も拒否されます。push先のリモートと、[GitHub CLI](https://cli.github.com) の `gh` も必要です。

`mode local` が変えるのはローカルのモードだけです。`mode github` は、[`stack.trunkUpstream`](#トランクの上流に積み直す) が未設定なら有効にします。これにより、スタックは誰もpullしていないローカルの `main` ではなく、`origin/main` に追従します。

### githubモード

githubモードのスタックでは、`git stack submit` が `gh api` を使って、GitHub上のプルリクエストも最新に保ちます。

1. localモードと同じく、まずブランチをpushします。すべてのpushが成功しない限り、GitHub上のプルリクエストには触りません。
2. 一番下のブランチから順に、そのブランチをheadとする、開いているプルリクエストを探します。なければ、1つ下のブランチに向けて作ります。一番下のブランチはトランクに向けます。タイトルと本文の決め方は `gh pr create --fill` と同じです。コミットが1つなら、その件名と本文を使います。2つ以上なら、ブランチ名と、件名の一覧を使います。別のブランチに向いているプルリクエストは向け直します。
3. それらのプルリクエストでGitHubのスタックを作ります。一番下のプルリクエストがすでにスタックに入っていれば、そのスタックに追加します。

```sh
git stack mode github
git stack submit
# pushed feature-a to origin (new branch)
# pushed feature-b to origin (new branch)
# opened #12 for feature-a onto main
# opened #13 for feature-b onto feature-a
# created GitHub stack #14: #12, #13
```

スタックをgithubモードに切り替えると、すでにあるプルリクエストを下から順に集めて、GitHubのスタックにします。残りのプルリクエストは `submit` が作ります。github.com上でプルリクエストが追加または削除され、GitHubのスタックが変わっていた場合、`submit` はその変更を元に戻さず、警告だけを出します。自分のコミットがないブランチがあると、`submit` は何もpushせずに止まります。GitHubがそのようなブランチのプルリクエストを作れないためです。

`git stack merge` は、今のブランチのプルリクエストのマージをGitHubに依頼し、すぐに戻ります。GitHubはスタックとしてマージするので、それより下のプルリクエストもすべてマージされます。今のブランチまでの全ブランチが、git-stackが最後にpushした内容と完全に一致している必要があります。依頼にはSHAも添えるので、GitHubがマージするのはレビューされた内容です。マージはGitHub上で行われ、結果は `sync` で取り込みます。localモードでは `merge` は拒否されます。ホスティングサービス上でマージしてから `sync` を実行してください。

githubモードのスタックでは、`git stack sync` は積み直しをせず、GitHubが行った結果を取り込みます。一番下がマージされると、GitHubが残りのスタックを自分でrebaseするためです。

- プルリクエストがマージされたブランチは、`drop` と同じようにスタックから外します。refは残るので、自分で、またはworktree用のツールで削除してください。
- それ以外のブランチはリモートの先端に移します。worktreeでチェックアウトされていれば、そこで `reset --keep` を行います。ベースとpushしたSHAも、その位置で記録し直します。
- リモートにないコミットを持つブランチは、その上のブランチとともに、そのまま残します。`sync` はそれらの名前を表示し、0以外の終了コードで終わります。

`restack` を実行すれば、githubモードのスタックも積み直せます。その結果は `submit` でpushします。`stack.trunkUpstream` が有効なら、スタックはGitHub上のトランクである `origin/main` に追従します。githubモードでは、通常この動作が適しています。

## worktree

スタックの情報はリポジトリの全worktreeが共有するgit configにあります。`tree`、`restack`、`sync`、`drop` からは、どのworktreeでも同じスタックが見えます。

別のworktreeでチェックアウトされているブランチは、こちらではチェックアウトできません。そのため `restack`、`sync`、`drop` は、そのworktreeの中で `git -C <worktree> rebase ...` を実行します。コンフリクトした場合はそのrebaseを中止し、`git checkout <branch>` ではなく `cd <worktree>` を案内します。

そのworktreeが次のどれかに当てはまる時は、そのブランチと、上に積まれたブランチをすべて飛ばし、スタックの残りを積み直します。

- 追跡中のファイルに、コミットしていない変更がある
- rebaseやmergeの途中である
- ディスク上に存在しない

この場合、コマンドは `done.` の代わりに飛ばしたブランチの一覧を表示し、0以外の終了コードで終わります。すでに最新のブランチが飛ばされることはありません。

2つのworktreeで同時に積み直すと、git configのロックがぶつかることがあります。git-stackはロックされた書き込みを約1秒間やり直します。それより長く残るロックは、強制終了されたgitが残したものです。git-stackは自動では削除せず、ロックファイルの場所を表示します。

### アンカー

git-wtのようなworktree用のツールは、worktreeを作るたびにブランチを1つ作ります。このブランチは自分のコミットを持たずにトランクの上にあり、その上にスタックを作っていくことになります。アンカーとして登録すると、git-stackがこのブランチの役割を認識します。

```sh
git stack anchor feature-x      # -> anchored feature-x; anchor(s): feature-x
git stack anchor                # 引数なし -> anchor(s): feature-x
git stack unanchor feature-x    # -> unanchored feature-x; no anchor left
```

アンカーはどのスタックにも含まれません。アンカーの上で `git stack create` を実行すると、新しいブランチの親にはアンカーのトランクが記録されます。そのためスタックはトランクの上に積み直され、最初のPRもトランクに向きます。アンカー自体がrebaseされることはありません。

アンカーが加えるのは、どのスタックが属しているかという情報です。アンカーの上に作ったブランチと、さらにその上に作ったブランチは、すべて `branch.<name>.stackAnchor` を記録します。スタックの根だけでなく全ブランチに持たせるのは、マージされた根を削除すると、その設定も一緒に消えるためです。

`git stack tree` は、各アンカーをトランクの下の見出しとして描き、属するスタックを1段深く表示します。

```
  main (trunk)
    feature-x (anchor)
      feat-a (1 commit(s))
      * feat-b (1 commit(s))
      fix-c (2 commit(s))
    other-branch (1 commit(s))
```

見た目は親のようですが、親ではありません。`feat-a` と `fix-c` は `main` の上に積み直されます。

トランクが先に進むと、見出しは ``(anchor, N behind; run `git stack sync`)`` になります。アンカーの上に作ったブランチがすべて削除されると `(anchor, done)` になり、worktree用のツールでworktreeを削除してよい状態だと分かります。

git-stackがアンカーやworktreeを削除することはありません。worktree用のツールがアンカーのブランチを削除すると、次に実行したgit-stackのコマンドが登録を外し、そのことを表示します。アンカーに残っていたスタックはトランクの上の普通のスタックになります。

スタックの根で `git stack down` を実行すると、トランクではなくアンカーに移ります。トランクはたいてい別のworktreeでチェックアウトされていて、次のスタックを作る場所はアンカーだからです。アンカーで `git stack up` を実行すると、そのスタックに移ります。スタックが2つ以上あれば、一覧を表示します。

#### アンカーでの `sync`

アンカーか、アンカーに属するスタックのブランチで `git stack sync` を実行すると、そのアンカーだけが対象になります。

1. 今のスタックだけでなく、アンカーに属する全スタックを、トランクの上に積み直します。`stack.trunkUpstream` が有効なら、トランクの上流の上に積み直します。
2. 親を失ったブランチのうち、そのアンカーに属するものだけを修復します。それ以外は別のworktreeのもので、スタックを編集している途中かもしれないためです。`sync` は残した数を表示します。`git stack sync --all` なら、それらも修復します。
3. アンカーを積み直しに使ったのと同じトランクのrefまでfast-forwardします。次にアンカーの上に作るスタックは、そこから始まります。worktreeでチェックアウトされているアンカーは、そこで `git -C <worktree> merge --ff-only` を実行して進めます。チェックアウトされていないアンカーは `git update-ref` で動かします。アンカーが自分のコミットを持つ場合や、そのworktreeにコミットしていない変更や途中の操作がある場合は、警告を出して動かしません。

それ以外の場所で実行した `sync` は通常どおり動き、リポジトリ内の親を失ったブランチをすべて修復します。

すでにスタックが載っているブランチも、自分のコミットを持たずにトランクの上にあれば、アンカーにできます。載っていたスタックはトランクの上に移り、アンカーに属するようになります。この時に変わるのは記録だけで、rebaseは次の `sync` が行います。自分のコミットを持つブランチはアンカーにできません。

トランクはアンカーにできません。アンカーを親にすることもできず、`track` と `parent` は拒否します。`unanchor` を実行してもスタックは残り、トランクの上の普通のスタックになります。

## 開発

テストは `test/` にあり、`init_test.rb`、`sync_test.rb`、`drop_test.rb` のように話題ごとに分かれています。共通の仕組みは `test/support/helper.rb` にあります。

各ファイルはSpinelのスナップショットテストです。使い捨てのリポジトリでコマンドを実行し、出力と終了ステータスをそのまま書き出します。`spin test` は各ファイルをSpinelでコンパイルし、書き出した内容を、隣にコミットされたスナップショットと比べます。動作が変わると差分として現れます。

```sh
spin test                 # テストを実行し、出力をスナップショットと比べる
spin test --regen         # 意図した変更の後で、スナップショットを更新する
```

テストは普通のRubyプログラムでもあるので、SpinelがなくてもCRubyで出力や再生成ができます。

```sh
ruby test/sync_test.rb                                 # 1ファイル分の記録を表示する
ruby test/sync_test.rb > test/sync_test.rb.expected    # そのスナップショットを作り直す
```

既定ではCRubyでRubyスクリプトをテストします。別のビルドをテストするには、`GIT_STACK` で指定します。

```sh
GIT_STACK="$PWD/build/bin/git-stack" ruby test/sync_test.rb   # Spinelでコンパイルしたバイナリ
```

CIではRuboCopも実行します。Spinelで問題が起きる規則と、このコードに合わない規則は `.rubocop.yml` で無効にしています。RuboCopに新しく加わった規則も同じ問題を起こすことがあるので、`-a` で自動修正した時は、変更を確かめてから残してください。

```sh
bundle install
bundle exec rubocop
```

## ライセンス

MITライセンスです。[LICENSE](LICENSE) を見てください。
