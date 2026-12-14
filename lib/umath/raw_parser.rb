# frozen_string_literal: true

module Umath
  # The internal raw-tree boundary: the legacy preprocessing, then the
  # grammar, then the declared syntax bindings, which carry the raw tree.
  #
  # Internal and for tests and parity replay only; not public API. The
  # public Umath.parse, which returns the typed language model, is
  # built on top of it.
  module RawParser
    # +text+: the grammar input (see Preprocessor::Result), nil when the
    # input has no formula part; +label+/+labeled+: the label split off by
    # preprocessing; +tree+: the raw tree of the normalized grammar (Hashes,
    # Arrays and Parsanol::Slice leaves; scripts/unwrap.rb turns it into the
    # legacy tree), nil when +text+ is nil; +model_data+: the same
    # tree as plain Hashes, Arrays and Strings with String keys (the typed
    # model's construction input); +engine+: the engine that produced it.
    Result = Struct.new(:text, :label, :labeled, :tree, :model_data, :engine, keyword_init: true)

    module_function

    def parse(input, decimal: ".", engine: :ruby)
      entry = entry_for(decimal)
      mode = Engine.resolve(engine)
      pre = Preprocessor.call(normalize_input(input))
      result = Result.new(text: pre.text, label: pre.label, labeled: pre.labeled)
      return result if pre.text.nil?

      if mode == :native
        return native_result(input, pre, decimal, entry, fallback: engine == :auto)
      end

      loaded = Umath.artifacts
      shape = Engine.run(loaded.parse, entry, pre.text)
      bound = loaded.bindings.apply(entry, shape)
      result.tree, result.model_data = [Configuration::TREE_CAPTURE, Configuration::MODEL_BINDING].map do |key|
        bound.fetch(key) { raise ArtifactError, "the declared bindings did not produce #{key}" }
      end
      result.engine = Engine.last_engine
      result
    end

    # The native tier's result: the umath-rs engine runs through the magnus
    # extension and reports the whole boundary in one envelope (the bound
    # declared trees with slice wires, with the refusal policy the offsets
    # share). The engine preprocesses the caller input itself; the Ruby
    # Preprocessor's text must agree byte for byte. Input too deep for a
    # worker thread, or over the engine's recursion limit, reruns on the
    # Ruby engine under engine: :auto.
    def native_result(source, pre, decimal, entry, fallback:)
      if Engine.too_deep_for_native_thread?(pre.text)
        Engine.record(:native)
        unless fallback
          raise Engine.native_too_deep(
            pre.text, "nesting depth over #{Configuration::THREAD_NATIVE_DEPTH} off the main thread"
          )
        end

        return ruby_result(pre, decimal, entry)
      end

      envelope = Umath::Native.envelope(source, decimal)
      raise ArtifactError, "the engine's preprocessed text disagrees with the Ruby Preprocessor's" unless envelope["error"] || envelope["text"] == pre.text

      if (error = envelope["error"])
        Engine.record(:native)
        case error.fetch("category")
        when "recursion_limit", "call_depth_limit"
          unless fallback
            raise Engine.native_too_deep(pre.text, "the engine's recursion limit")
          end

          return ruby_result(pre, decimal, entry)
        when "invalid_argument"
          raise ArgumentError, error.fetch("message")
        else
          root = Umath.artifacts.parse.root_atom(entry)
          raise Engine.native_parse_error(error, source, pre.text, root)
        end
      end

      Engine.record(:native)
      bound = envelope.fetch("bound")
      Result.new(text: pre.text, label: pre.label, labeled: pre.labeled,
                 tree: Umath::Native.raw_tree(bound.fetch(Configuration::TREE_CAPTURE.to_s)),
                 model_data: bound.fetch(Configuration::MODEL_BINDING.to_s),
                 engine: :native)
    end

    # The pure-Ruby engine's result.
    def ruby_result(pre, decimal, entry)
      loaded = Umath.artifacts
      shape = Engine.run(loaded.parse, entry, pre.text)
      bound = loaded.bindings.apply(entry, shape)
      Result.new(text: pre.text, label: pre.label, labeled: pre.labeled,
                 tree: bound.fetch(Configuration::TREE_CAPTURE),
                 model_data: bound.fetch(Configuration::MODEL_BINDING),
                 engine: :ruby)
    end

    def entry_for(decimal)
      Configuration::DECIMAL_ENTRIES.fetch(decimal) do
        raise ArgumentError,
              "unsupported decimal marker #{decimal.inspect} " \
              "(supported: #{Configuration::DECIMAL_ENTRIES.keys.map(&:inspect).join(', ')})"
      end
    end

    # +input+ as valid UTF-8, or an ArgumentError.
    def normalize_input(input)
      raise ArgumentError, "input must be a String, got #{input.class}" unless input.is_a?(String)

      text = input.encoding == Encoding::UTF_8 ? input : input.encode(Encoding::UTF_8)
      raise ArgumentError, "input is not valid UTF-8" unless text.valid_encoding?

      text
    rescue EncodingError => e
      raise ArgumentError, "input cannot be converted to UTF-8: #{e.message}"
    end
  end
end
