# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe "Ractor safety" do
  def ractor_value(ractor)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  end

  before do
    skip "Ractor is required" unless defined?(Ractor) && Ractor.respond_to?(:new)
  end

  it "parses with the Ruby and native engines in a worker Ractor" do
    input = "x^2+1"
    expected = Umath.parse(input, engine: :ruby)
    expected_lookup = Umath::Symbols.lookup("x")
    # Warm constants that the worker does not autoload on Ruby < 3.4.
    Umath::Preprocessor.call(input)
    Umath::Engine.native_available?

    actual = ractor_value(Ractor.new(input) do |text|
      ruby_doc = Umath.parse(text, engine: :ruby)
      native_doc = if Umath::Engine.native_available?
                     Umath.parse(text, engine: :native)
                   end
      [
        ruby_doc.class.name,
        ruby_doc.decimal,
        ruby_doc.expression.class.name,
        native_doc&.class&.name,
        native_doc&.decimal,
        native_doc&.expression&.class&.name,
        Umath::Engine.native_available?,
        Umath::Symbols.lookup("x"),
        Umath::Preprocessor.call(text).text,
      ]
    end)

    expect(actual[0, 3]).to eq(
      [expected.class.name, expected.decimal, expected.expression.class.name],
    )
    if actual[6]
      expect(actual[3, 3]).to eq(actual[0, 3])
    end
    expect(actual[7]).to eq(expected_lookup)
  end

  it "scopes Context.with and restores the previous context" do
    other = Umath::Context.new

    Umath::Context.with(other) { expect(Umath::Context.current).to be(other) }

    expect(Umath::Context.current).to be(Umath::Context.default)
  end

  it "keeps thread-local state to the Context's own scope" do
    Umath.parse("x", engine: :ruby)

    expect(Thread.current.keys.grep(/umath/)).to be_empty
  end
end
