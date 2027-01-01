# frozen_string_literal: true

module GitStack
  class Git
    # Every write to git config, and reading a key that holds several values. Other
    # reads go through `Git.out`: only a write needs the lock.
    #
    # Each write is false when git fails for any reason but the lock -- unsetting an
    # absent key is one, and callers ignore it.
    class Config
      # How often a write retries a lock another git holds, and the pause between
      # tries. Not left to git: a held config lock fails at once, with no timeout
      # setting like refs' `core.filesRefLockTimeout`, so two worktrees restacking
      # together would fail whichever wrote second.
      LOCK_TRIES = 20
      LOCK_PAUSE = 0.05
      private_constant :LOCK_TRIES, :LOCK_PAUSE

      class << self
        # The values of a key that holds several, in config order.
        #
        # `map`/`reject` rather than an `each`/`<<` accumulator, here and wherever
        # git-stack filters a `split`: a fresh `[]` fed from a block widens to
        # `Array[untyped]`. Spinel resolves these array methods only on a concrete
        # receiver, so a chain must start at something typed (a `split`, `keys`, or a
        # pinned parameter).
        #
        # `uniq` because a hand-written `config --add` can list a value twice, which
        # validating a command's input cannot prevent (#83).
        def get_all(key)
          Git.out("config --get-all #{Git.sh(key)}").split("\n").map(&:strip).reject(&:empty?).uniq
        end

        def set(key, value)
          write("#{Git.sh(key)} #{Git.sh(value)}")
        end

        # Not `add`: Spinel then types it by every `add` in the program, and it widens to
        # untyped.
        def add_value(key, value)
          write("--add #{Git.sh(key)} #{Git.sh(value)}")
        end

        def unset(key)
          write("--unset #{Git.sh(key)}")
        end

        def unset_all(key)
          write("--unset-all #{Git.sh(key)}")
        end

        private

        # A lock still held after every try is a leftover from a killed git, which
        # waiting cannot fix. It is never removed here: it may yet belong to a live
        # write. Nor is `core.lockfilePid` asked for its owner: git writes no PID file
        # for the config lock.
        #
        # The failure is told apart by git's message, hence `LC_ALL=C`: the exit status
        # is only `$? == 0` under Spinel (see `Git.ok?`), and the message is translated.
        def write(args)
          LOCK_TRIES.times do |tries|
            sleep(LOCK_PAUSE) if tries > 0
            err = `LC_ALL=C git config #{args} 2>&1 >/dev/null`
            return true if $? == 0
            return false unless err.include?("could not lock config file")

            # Any other reason (a read-only `.git`, as under a sandbox) leaves no lock to
            # wait for, and naming one would send the user after a file that is not there.
            Output.die("cannot write git config: #{err.strip.delete_prefix("error: ")}") unless err.include?("File exists")
          end
          lock = "#{Git.out("rev-parse --path-format=absolute --git-common-dir")}/config.lock"
          Output.die("git config is locked by '#{lock}'.\n" \
                     "If no git command is running, a killed one left it behind; remove it and re-run.")
          false
        end
      end
    end
  end
end
