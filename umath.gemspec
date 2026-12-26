# frozen_string_literal: true

require_relative "lib/umath/version"

Gem::Specification.new do |spec|
  spec.name = "umath"
  spec.version = Umath::VERSION
  spec.authors = ["Ribose Inc."]
  spec.email = ["open.source@ribose.com"]

  spec.summary = "UnicodeMath parser by Plurimath."
  spec.description = <<~DESCRIPTION
    UnicodeMath parser extracted from Plurimath: a compiled Parsanol grammar
    whose parse result is a typed UnicodeMath model declared with LutaML
    Model. The native engine is the umath-rs crate through a magnus
    extension; the pure-Ruby Parsanol engine serves when the extension is
    absent.
  DESCRIPTION

  spec.homepage = "https://github.com/plurimath/umath"
  spec.license = "BSD-2-Clause"

  spec.required_ruby_version = Gem::Requirement.new(">= 3.2.0")

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/plurimath/umath"
  spec.metadata["changelog_uri"] = "https://github.com/plurimath/umath/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  # Only what the gem reads at run time (the code, the parse and Ruby
  # bindings artifacts and the symbol catalog), plus its documentation,
  # the extension the ruby-platform gem compiles on install, and the
  # Rust manifests that build pins.
  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["lib/**/*.rb", "ext/umath_native/**/*", "Cargo.toml", "Cargo.lock",
        "artifacts/umath.json", "artifacts/umath.bindings.ruby.json",
        "data/umath-symbols.json", "schema/*.json", "docs/*.adoc", "README.adoc", "CHANGELOG.md", "LICENSE.md"]
      .select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.extensions = ["ext/umath_native/extconf.rb"]

  spec.add_dependency "lutaml", "~> 0.12.48"
  spec.add_dependency "parsanol", "~> 1.7"
  spec.add_dependency "rb_sys", "~> 0.9"
end
