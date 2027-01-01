# frozen_string_literal: true

# For the tests that reach GitHub: test/support/fake-gh stands in for `gh`, and each
# scenario points FAKE_GH at a directory of its own.

$fake = "#{$root}/test/support/fake-gh"
ENV["GIT_STACK_GH"] = $fake

def fake(args)
  setup("#{$fake} --fake #{args}")
end

def gh_state
  puts gval("#{$fake} --fake state")
end

# The `gh api` calls made since the last look, then forgotten.
def gh_calls
  puts gval("cat \"$FAKE_GH/log\" 2>/dev/null; rm -f \"$FAKE_GH/log\"")
end
