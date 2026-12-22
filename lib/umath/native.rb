# frozen_string_literal: true

require "json"
require "parsanol"

module Umath
  # The MRI native tier: the platform gem's compiled extension defines the
  # transport queries and the two parse requests on this module through
  # magnus (umath-rs's `ruby` feature); this Ruby side only reports
  # availability and turns the engine's JSON envelopes into the raw tree,
  # the bound model data and the errors the parser raises on purpose. When
  # the extension is absent (a source install without a Rust toolchain, or
  # an engine without C-extension support), the pure-Ruby Parsanol engine
  # serves instead — see Engine.
  module Native
    SLICE_KEYS = %w[column length line offset value].freeze

    class << self
      # First call performs the lazy extension load: binding the statically
      # linked engine costs on startup, and `require "umath"` must stay
      # cheap for consumers that only configure up front.
      def available?
        native_load!
        extension_loaded?
      end

      def extension_loaded?
        native_load! == :loaded
      end

      # The engine's reply for +input+ (normalized caller UTF-8) at +decimal+:
      # the envelope Hash, with the refusal decoded when the engine refused.
      def envelope(input, decimal)
        native_load!
        # Raw trees nest deeper than JSON's default limit of 100.
        JSON.parse(parse_legacy_json(input, decimal), max_nesting: false)
      end

      # The bound tree from the envelope: Hashes with symbol keys and
      # Parsanol::Slice leaves, the shape the declared Ruby bindings
      # produce on the pure-Ruby engine. Iterative: a tree nests as deep
      # as its input recurses, and a recursive conversion overflows the
      # Ruby stack the pure-Ruby engine does not reach.
      def raw_tree(value)
        root = tree_node(value)
        return root unless root.is_a?(Hash) || root.is_a?(Array)

        stack = [[value, root, tree_children(value), 0]]
        until stack.empty?
          _source, built, children, index = stack.last
          if index == children.size
            stack.pop
            next
          end

          key, raw = children[index]
          stack.last[3] = index + 1
          child = tree_node(raw)
          if built.is_a?(Array)
            built << child
          else
            built[key] = child
          end
          stack << [raw, child, tree_children(raw), 0] if child.is_a?(Hash) || child.is_a?(Array)
        end
        root
      end

      private

      def tree_node(value)
        case value
        when Hash
          if value.keys.sort == SLICE_KEYS
            Parsanol::Slice.new(value.fetch("offset"), value.fetch("value").dup.force_encoding(Encoding::UTF_8))
          else
            {}
          end
        when Array then []
        else value
        end
      end

      def tree_children(value)
        case value
        when Hash then value.to_a.map { |key, item| [key.to_sym, item] }
        when Array then value.each_with_index.map { |item, index| [index, item] }
        else []
        end
      end

      private

      def native_load!
        state = Thread.current[:umath_native_state] ||= :pending
        return state unless state == :pending

        Thread.current[:umath_native_state] = load_extension
      end

      # rake-compiler installs the extension under the running Ruby's
      # version directory; a source install puts it on the load path flat.
      def load_extension
        return :loaded if respond_to?(:parse_legacy_json)

        require "umath/#{RUBY_VERSION.split(".").take(2).join(".")}/umath_native"
        :loaded
      rescue LoadError
        begin
          require "umath/umath_native"
          :loaded
        rescue LoadError
          :unavailable
        end
      rescue StandardError => e
        unsafe = (defined?(Ractor::IsolationError) &&
                  e.is_a?(Ractor::IsolationError)) ||
                 (defined?(Ractor::UnsafeError) &&
                  e.is_a?(Ractor::UnsafeError))
        raise unless unsafe

        :unavailable
      end
    end

    # The transport functions (abi_version, engine_version,
    # parse_legacy_json, parse_model_json) exist once the extension loads,
    # so the first reference to this module loads it; a platform without
    # the extension stays on the pure-Ruby engine.
    available?
  end
end
