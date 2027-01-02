# git-stack

A Ruby CLI that Spinel, an ahead-of-time Ruby compiler, turns into a native binary. CRuby runs the same source, so every change has to work in both. The program uses no gems.

## Checks

Run from the repository root, in a UTF-8 locale. `LC_ALL=C` breaks the tests with non-ASCII branch names.

```sh
ruby test/sync_test.rb | diff -u test/sync_test.rb.expected -    # one test file, CRuby
bundle exec rubocop
spin test                                                        # every test file, compiled
spin build && test/binary_test.sh | diff -u test/binary_test.sh.expected -
spinel --emit-rbs bin/git-stack.rb --output=/tmp/emitted.rbs && diff -u test/git-stack.rbs.expected /tmp/emitted.rbs
```

- The snapshots are the only oracle. Regenerate one only for an intended change, and read its diff.
- `spinel --version` has to match `SPINEL_REF` in `.github/workflows/ci.yml`, or the RBS comparison means nothing.
- Never run two `spinel-doctor` at once: they mix their results through shared temp files.
- A wrapper passed as `GIT_STACK` must not change directory, or the tests run against this repository.

## Layout

- A directory under `lib/git_stack/` is a namespace, and a file is named after its class as Zeitwerk would. Every function belongs to a class. `test/names_test.rb` checks this.
- `git/` runs git and knows nothing about stacks. Nothing outside it writes a git command: pass values to a method there, which quotes them. A branch goes to `checkout` or `branch -D` by its bare name, and everywhere else as `Git::Rev.branch`, or as the string `Git::Branches.ref` in a list or a hash. A `Git::Rev` is what git is given for one commit, so a method that asks about one takes that, not a string.
- Read git's output with `Git.out`, which raises when git fails. Use `Git.out_or_empty` only where a failure is an answer, such as an option an older git lacks: anywhere else, "" reads as "there is none", and a branch is moved or dropped for it.
- What git or gh answers leaves `git/` and `Github` as a name, a number, or an object that holds what was read and asks nothing more, such as `Git::Distance`. For many at once, a class like `Git::Distances` reads them together and hands out one at a time. Do not add a method that asks git to such an object: it would cost a process per branch, and hide when the value is from. Whatever reads or writes a stack's settings goes in `stack/`.
- `Stack::Settings` reads git config once and remembers it, for the classes in `stack/` that answer for the settings. Write config through it, and add a new key to `KEYS`, or it reads as unset.
- A stack's anchor and mode are recorded on each of its branches, which have to agree. Write them to a whole stack through `Stack::Members`, which is also the place for a new setting of that kind, and put a branch on a parent the user named through `Stack::Placement`, which has to carry it over.
- To stop with an error, `raise Error` with the message. Only `Cli` prints it and exits.
- A command prints what came of it, and what it was asked for. Outside `commands/`, print only progress and warnings that have to appear as they happen.
- A command declares its own arguments: `max_operands`, `accepts?`, `needs_repo?`.
- Class methods go in one `class << self`.

## Spinel

Code that compiles and runs may still be unusable: one widened value makes its callers `untyped`. After touching a collection or a signature, compare the emitted RBS. The ceiling for `untyped` is 0.

- Widen: `partition`, `fetch` with a default, `filter_map`, arrays of arrays, an array or a hash of objects of our own classes, such as `Stack::Branch`, `zip` with a block, a `{}` filled and then passed on in one method, class methods named like a builtin (`first`, `include?`, `add`), and a class method named like the instance method it calls.
- Keep their types: `hash[key] || ""`, `first || ""`, `reject(&:empty?)`, `it`, keyword arguments, arrays filled with `<<`.
- `Data.define` adds no `untyped`, but what is read from one can turn a `String` into a `String?`, which a class with `attr_reader` does not.
- "None" is `""` rather than `nil`.
- `$stdout.tty?` crashes the binary in a terminal, and no check shows it.

Try an idiom that is not listed by itself, and compare the RBS before using it.

## Comments

Write a comment only if someone changing the code would go wrong without it, and no name, test or emitted type would tell them. That is usually why the obvious alternative is not used. There is no length limit.

- State the present constraint. History and measurements go in the commit message, and an issue is a short `(#96)`.
- In tests, explain what a fixture's shape is for, or what would go wrong unnoticed.

## Documents and CI

- `README.ja.md` translates `README.md`. Change both in the same pull request; sample output stays in English.
- After changing a `uses:` line, run `gh actions-lock`. Write a full version tag, not a SHA.
- A new job in `ci.yml` also goes into `needs` and the condition of `CI passed`.
