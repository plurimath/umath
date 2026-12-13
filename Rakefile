# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"

# Every spec. Without Umath_REQUIRE_NATIVE=1 the native-engine examples
# skip where the Umath native extension is not available; the corpus
# replay spec runs only with a captured report (see the replay workflow).
RSpec::Core::RakeTask.new(:spec)

# The native engine's extension: built for the running Ruby into
# lib/umath (rakelib/compile.rake). A no-op when no Rust toolchain is
# installed (extconf emits a stub Makefile); the pure-Ruby engine serves.
task default: %i[compile spec]
