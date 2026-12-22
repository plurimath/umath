# frozen_string_literal: true

module Umath
  # Runs the grammar on the Ruby Parsanol engine with Parslet-compatible
  # memo decisions (the legacy grammar's mode), maps failures to Umath
  # errors and records the engine that produced the result per thread.
  # The native tier runs the umath-rs engine through its magnus extension
  # (Umath::Native); RawParser drives both and reruns the Ruby engine when
  # the native tier hits its recursion limit.
  #
  # Internal.
  module Engine
    LAST_ENGINE_KEY = :umath_last_engine
    OPENING = ["(", "[", "{"].freeze
    CLOSING = [")", "]", "}"].freeze

    module_function

    def last_engine
      Thread.current[LAST_ENGINE_KEY]
    end

    def native_available?
      Umath::Native.available?
    rescue LoadError, StandardError
      false
    end

    # The engine (:native or :ruby) that +engine+ (one of ENGINES) runs.
    def resolve(engine)
      case engine
      when :auto then native_available? ? :native : :ruby
      when :ruby then :ruby
      when :native
        return :native if native_available?

        raise EngineUnavailable,
              "engine: :native requested but the Umath native extension " \
              "is not available on this platform (#{RUBY_PLATFORM}, Ruby #{RUBY_VERSION})"
      else
        raise ArgumentError,
              "unknown engine #{engine.inspect} (use #{Configuration::ENGINES.map(&:inspect).join(', ')})"
      end
    end

    # Parses the preprocessed grammar input +text+ on the Ruby engine and
    # returns the grammar shape. A ParseError reports its position in the
    # grammar input; Umath::Parser relocates it into the caller's text.
    def run(artifact, entry, text)
      record(:ruby)
      run_ruby(artifact, entry, text)
    end

    # The native engine's refusal envelope as the ParseError the producer
    # reports, positioned in the preprocessed grammar input like the Ruby
    # engine's: the Deepest pass reruns on the Ruby engine (the refusal
    # position does not depend on the engine), and the envelope's offset
    # stands when that pass gives none.
    def native_parse_error(error, source, grammar_text, root)
      byte = deepest_position(ruby_cause(root, grammar_text))
      byte ||= error["byte_offset"] &&
               grammar_byte_from_caller_byte(source, grammar_text, error["byte_offset"])
      char = byte && grammar_text.byteslice(0, byte).force_encoding(Encoding::UTF_8).scrub.length
      where = byte ? " at character #{char} (byte #{byte})" : ""
      detail = error["message"].lines.first.to_s.strip[0, 200]
      ParseError.new("UnicodeMath input rejected#{where}: #{detail}",
                     input: grammar_text, byte_offset: byte, char_offset: char)
    end

    # Input nested deeper than +Configuration::THREAD_NATIVE_DEPTH+ never
    # reaches the native engine off the main thread (see too_deep_for_native_thread?).
    def native_too_deep(text, detail)
      NestingTooDeep.new(
        "UnicodeMath input nests deeper than the native engine's recursion limit " \
        "(#{detail}); use engine: :ruby or engine: :auto",
        input: text, byte_offset: nil, char_offset: nil,
      )
    end

    def too_deep_for_native_thread?(text)
      return false if Thread.current.equal?(Thread.main)

      depth = 0
      max = 0
      text.each_char do |char|
        if OPENING.include?(char)
          depth += 1
          max = depth if depth > max
        elsif CLOSING.include?(char)
          depth -= 1 if depth.positive?
        end
      end
      max > Configuration::THREAD_NATIVE_DEPTH
    end

    def run_ruby(artifact, entry, text)
      root = artifact.root_atom(entry)
      root.parse(text, compatibility: :parslet)
    rescue Parsanol::RecursionLimitExceeded => e
      # parsanol 1.3.134+ raises this for native deep nesting.
      raise NativeRecursionLimit, e.message.lines.first.to_s.strip, cause: nil
    rescue Parsanol::ParseFailed => e
      raise parse_error(e, root, text)
    rescue SystemStackError
      raise NestingTooDeep.new(
        "UnicodeMath input nests too deeply for the ruby engine (Ruby stack exhausted)",
        input: text, byte_offset: nil, char_offset: nil,
      )
    rescue Parsanol::PARG::Error, Parsanol::GrammarError, Parsanol::Native::UnsupportedGrammar => e
      raise ArtifactError, "the grammar artifact cannot be used: #{e.class}: #{e.message}"
    end

    # Both engines report the refusal position from the Ruby engine's
    # Deepest reporter pass. The native engine's own position can stop
    # earlier, at the start of a multi-character terminal or of an
    # unclosed string or fence, so a native refusal reruns that pass and
    # the position does not depend on the engine. Only refusals pay for
    # the pass. When it gives no position (the Ruby stack is exhausted),
    # the native position stands.
    def parse_error(error, root, text)
      byte = deepest_position(ruby_cause(root, text))
      char = byte && text.byteslice(0, byte).force_encoding(Encoding::UTF_8).scrub.length
      where = byte ? " at character #{char} (byte #{byte})" : ""
      ParseError.new("UnicodeMath input rejected#{where}: #{error.message.lines.first.to_s.strip[0, 200]}",
                     input: text, byte_offset: byte, char_offset: char)
    end

    # The envelope's refusal offset addresses the caller input; the
    # producer's positions address the preprocessed grammar text. The
    # grammar character whose caller position first reaches +caller_byte+
    # is the same failure point, so its grammar byte is the answer.
    def grammar_byte_from_caller_byte(source, grammar_text, caller_byte)
      map = SourceMap.build(source)
      grammar_text.each_char.with_index do |_, index|
        char, byte = map.caller_position(index)
        return grammar_text.byteslice(0, index).bytesize if char && byte >= caller_byte
      end
      nil
    end

    def ruby_cause(root, text)
      root.parse(text, compatibility: :parslet, reporter: Parsanol::ErrorReporter::Deepest.new)
      nil
    rescue Parsanol::ParseFailed => e
      e.parse_failure_cause
    rescue SystemStackError
      nil
    end

    # Iterative: the cause tree of deeply nested input is as deep as the
    # input. Causes are shared between parents, so each one is visited once;
    # walking the shared graph as a tree took minutes on some refusals.
    def deepest_position(cause)
      deepest = nil
      seen = {}.compare_by_identity
      stack = [cause].compact
      until stack.empty?
        node = stack.pop
        next if seen.key?(node)

        seen[node] = true
        deepest = node.position if node.position && (deepest.nil? || node.position > deepest)
        stack.concat(node.children.compact)
      end
      deepest
    end

    def record(mode)
      Thread.current[LAST_ENGINE_KEY] = mode
    end

    private_class_method :run_ruby, :parse_error
  end
end
