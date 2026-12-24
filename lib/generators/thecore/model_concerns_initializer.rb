# frozen_string_literal: true

require 'prism'

module Thecore
  module Generators
    # Adds a registration (`Post.include MainAppConcernPost`) to the `<name>.model_concerns` initializer of
    # the Rails::Application or Rails::Engine class of a Ruby source, adding the initializer when
    # missing (thecore ADR 0020). Pure text in, text out.
    #
    # The class gets a comment when it has none: with a body, Style/Documentation wants one, and
    # `rubocop -A` can't write it (GEN-084).
    #
    # Only whole lines are inserted: a class or a block written on one line is left to a person.
    class ModelConcernsInitializer
      class Refused < StandardError; end

      BOOT_CLASS = /\A(::)?Rails::(Application|Engine)\z/
      COMMENTS = {
        'Application' => 'The Rails application.',
        'Engine' => 'Plugs this ATOM into the app that uses it: its models, actions, views and initializers.'
      }.freeze
      NAME = /\A["'][^"']*\.model_concerns["']/

      def initialize(source)
        @source = source
        @boot_class = find(Prism.parse(source).value) do |node|
          node.is_a?(Prism::ClassNode) && node.superclass&.slice.to_s.match?(BOOT_CLASS)
        end
      end

      def boot_class?
        !@boot_class.nil?
      end

      # The new source. `name` is used only when the initializer has to be written.
      def with(registration, name:)
        return insert("#{registration}\n", into: to_prepare_block, at: :top) if initializer

        raise Refused, 'the class is on one line' if one_line?(@boot_class)

        text = template(registration, name)
        documented(insert(@boot_class.body ? "\n#{text}" : text, into: @boot_class, at: :bottom))
      end

      private

      # `source` with a comment above the class, whose line has not moved.
      def documented(source)
        lines = source.lines
        index = @boot_class.location.start_line - 1
        return source if index.positive? && lines[index - 1].match?(/\A\s*#/)

        comment = COMMENTS.fetch(@boot_class.superclass.slice[/\w+\z/])
        lines.insert(index, "#{lines[index][/\A */]}# #{comment}\n").join
      end

      def initializer
        @initializer ||= find(@boot_class) do |node|
          call?(node, :initializer) && node.arguments&.slice.to_s.match?(NAME)
        end
      end

      def to_prepare_block
        block = find(initializer) { |node| call?(node, :to_prepare) && node.block }&.block
        return block unless block.nil? || one_line?(block)

        raise Refused, 'its model_concerns initializer has no to_prepare block on several lines'
      end

      # Right after the first line of `into`, or right before its last one, one level deeper.
      def insert(text, into:, at:)
        lines = @source.lines
        indent = lines[into.location.start_line - 1][/\A */]
        index = at == :top ? into.location.start_line : into.location.end_line - 1
        lines.insert(index, text.gsub(/^(?=.)/, "#{indent}  ")).join
      end

      def template(registration, name)
        <<~RUBY
          # Concerns on models, at boot and after every development code reload (thecore ADR 0020).
          # Keep it the last initializer: the ones declared after it would wait for it too.
          initializer '#{name}.model_concerns', after: 'thecore_backend_commons.default_modules' do |app|
            app.config.to_prepare do
              #{registration}
            end
          end
        RUBY
      end

      def find(node, &block)
        return node if block.call(node)

        node.compact_child_nodes.each do |child|
          found = find(child, &block)
          return found if found
        end
        nil
      end

      def call?(node, name)
        node.is_a?(Prism::CallNode) && node.name == name
      end

      def one_line?(node)
        node.location.start_line == node.location.end_line
      end
    end
  end
end
