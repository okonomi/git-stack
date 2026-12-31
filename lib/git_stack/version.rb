# frozen_string_literal: true

module GitStack
  PROG = "git stack"
  VERSION = "0.1.0"

  # Stamped with `spinel --version` by the Homebrew formula before `spin build`
  # (see Formula/git-stack.rb): a compiled binary cannot ask for its compiler's
  # revision at run time. An un-stamped build reports "unknown".
  SPINEL_REF = ""
end
