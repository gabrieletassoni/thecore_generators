# frozen_string_literal: true

require 'prism'

module Thecore
  # Finds the classes extended from `config.after_initialize` (thecore ADR 0020, private ticket 7868): that
  # block runs once, so after a development code reload the rebuilt class has lost the extension
  # until the server restarts. The extension belongs in `to_prepare`.
  #
  # Used by CheckPractices and, alone, by the ATOM CI line, which runs this file with plain `ruby`
  # in repos that don't bundle this gem: standard library only, no Rails here.
  #
  #   ruby reloadable_extensions.rb [DIR]   # exit 0 none, 1 found, 2 not readable
  module ReloadableExtensions
    Offence = Struct.new(:file, :line, :call) do
      def message
        "#{call} runs in after_initialize, once: the class loses it at the first development code " \
          'reload. Move it to to_prepare'
      end
    end

    class Unreadable < StandardError; end

    SOURCES = '{app,config,lib}/**/*.rb'
    TEMPLATES = %r{/templates/}
    # Only a class or a module answers these.
    EXTENDERS = [:include, :class_eval, :class_exec, :module_eval, :module_exec].freeze
    # Other objects have these too: only on a constant, or with one as argument.
    AMBIGUOUS = [:prepend, :extend, :instance_eval, :define_method, :define_singleton_method].freeze
    SENDERS = [:send, :public_send, :__send__].freeze
    # Never reloaded, so extending them once is right.
    NOT_RELOADED = %w[ThecoreSettings::Setting].freeze

    module_function

    # Yields the path and the reason of each file that can't be parsed; without a block it raises.
    def scan(root)
      raise Unreadable, "#{root}: no such directory" unless File.directory?(root)

      Dir.glob(SOURCES, base: root).grep_v(TEMPLATES).flat_map do |file|
        scan_file(File.join(root, file))
      rescue Unreadable => e
        raise unless block_given?

        yield(File.join(root, file), e.message)
        []
      end
    end

    def scan_file(path)
      source = File.read(path)
      return [] unless source.include?('after_initialize')

      parsed = Prism.parse(source)
      raise Unreadable, "#{path}: #{parsed.errors.first.message}" if parsed.errors.any?

      offences(parsed.value, path, inside: false)
    end

    def offences(node, path, inside:)
      found = extension(node) if inside
      inside = (inside || boot_hook?(node)) && !not_reloaded?(node)
      (found ? [Offence.new(path, node.location.start_line, found)] : []) +
        node.compact_child_nodes.flat_map { |child| offences(child, path, inside: inside) }
    end

    # `config.after_initialize do`, `ActiveSupport.on_load(:after_initialize) do`. Without a receiver
    # it is a model's own callback.
    def boot_hook?(node)
      return false unless method_call?(node) && node.block.is_a?(Prism::BlockNode)

      node.name == :after_initialize ||
        (node.name == :on_load && name_of(arguments_of(node).first) == :after_initialize)
    end

    # "User.include" when the node extends a class, nil otherwise.
    def extension(node)
      return "class #{node.constant_path.slice}" if node.is_a?(Prism::ClassNode) && node.superclass.nil?
      return if !method_call?(node) || not_reloaded?(node)

      method, arguments = sent(node)
      "#{receiver_of(node)}.#{method}" if extends?(node.receiver, method, arguments)
    end

    def extends?(receiver, method, arguments)
      EXTENDERS.include?(method) ||
        (AMBIGUOUS.include?(method) && [receiver, *arguments].any? { |node| constant?(node) })
    end

    # The method called and its arguments, seen through `send(:method, ...)`.
    def sent(node)
      arguments = arguments_of(node)
      return [node.name, arguments] unless SENDERS.include?(node.name)

      [name_of(arguments.first), arguments.drop(1)]
    end

    def name_of(node)
      node.unescaped.to_sym if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)
    end

    def not_reloaded?(node)
      method_call?(node) && NOT_RELOADED.include?(receiver_of(node).delete_suffix('.singleton_class'))
    end

    def method_call?(node)
      node.is_a?(Prism::CallNode) && !node.receiver.nil?
    end

    def receiver_of(node)
      node.receiver.slice.delete_prefix('::')
    end

    def arguments_of(node)
      node.arguments&.arguments.to_a
    end

    # A constant, or its singleton class.
    def constant?(node)
      node = node.receiver if node.is_a?(Prism::CallNode) && node.name == :singleton_class
      node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode)
    end

    def report(root, out: $stdout)
      found = scan(root)
      found.each { |offence| out.puts "#{offence.file.delete_prefix("#{root}/")}:#{offence.line}: #{offence.message}" }
      out.puts 'No class extended from after_initialize.' if found.empty?
      found.empty? ? 0 : 1
    rescue Unreadable => e
      out.puts e.message
      2
    end
  end
end

# Run alone, outside any Rails app.
exit Thecore::ReloadableExtensions.report(ARGV.fetch(0, '.')) if $PROGRAM_NAME == __FILE__ # rubocop:disable Rails/Exit
