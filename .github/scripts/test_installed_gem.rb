# frozen_string_literal: true

# The installed-gem smoke (the release train's per-platform job): the
# bundled engine loads without setup, parses on the native engine,
# refuses with the caller offset, and the pure-Ruby engine agrees — the
# two engines must give the same answer everywhere. Umath's native tier
# rides Parsanol's extension, so availability is that module's; the tier
# carries no version/ABI negotiation of its own.

require "umath"

abort "smoke: the native runtime is not available" unless Parsanol::Native.available?

parsed = Umath.parse('\frac{1+x}{2}', engine: :native)
abort "smoke: the native engine produced no formula" if parsed.expression.nil?
abort "smoke: the native engine did not run" unless Umath.last_engine == :native

ruby = Umath::RawParser.parse('\frac{1+x}{2}', engine: :ruby)
native = Umath::RawParser.parse('\frac{1+x}{2}', engine: :native)
abort "smoke: the engines disagree on the model" unless ruby.model_data == native.model_data
abort "smoke: the engines disagree on the tree" unless ruby.tree.inspect == native.tree.inspect

begin
  Umath.parse("a}b", engine: :native)
  abort "smoke: a}b must refuse"
rescue Umath::ParseError => e
  abort "smoke: the refusal lost its offset" if e.byte_offset != 1
end

puts "umath smoke: native runtime loaded, parsed, agreed"
