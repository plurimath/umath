# frozen_string_literal: true

# On Windows (mingw) ext/<gem>_native/extconf.rb falls back to the
# pure-Ruby engine: its stub Makefile installs no extension, so skip the
# native compile task there rather than let rake-compiler copy a missing
# .so.
if RUBY_PLATFORM.include?("mingw")
  task :compile do
    warn "umath: skipping the Rust extension (the pure-Ruby engine is used on Windows)"
  end
else
  require "rb_sys/extensiontask"

  # Load gemspec directly if GEMSPEC constant is not defined
  gemspec = defined?(GEMSPEC) ? GEMSPEC : Gem::Specification.load("umath.gemspec")

  RbSys::ExtensionTask.new("umath_native", gemspec) do |ext|
    ext.lib_dir = "lib/umath"
  end
end
