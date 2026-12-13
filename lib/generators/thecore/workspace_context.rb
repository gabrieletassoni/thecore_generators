require "thor/error"

module Thecore
  module Generators
    # Ruby port of thecore_code_extension's libs/workspaceContext.js
    # (specifically its `atomRootOf`/`hasGemspec` gemspec-presence-under-
    # vendor/submodules detection). The extension resolved context from a
    # right-clicked VS Code folder; here we resolve it from the invoking
    # process's `Dir.pwd`, since a terminal has no clicked folder — see
    # docs/adr/0002-thecore-generators-gem-and-generator-hook-mechanism.md in
    # the thecore repo.
    #
    # There is no AppContext/ATOMContext class pair here (unlike the JS
    # original): a generator only ever needs one thing from this module — the
    # absolute ATOM directory to redirect file placement to, or `nil` when
    # `cwd` (and no `--atom` override) resolves to plain host-app context, in
    # which case the generator leaves Rails' own default placement (relative
    # to `destination_root`, already the app root for a real `rails generate`
    # invocation) untouched.
    module WorkspaceContext
      # What `--atom=NAME` accepts: a directory name directly under vendor/submodules/, never a
      # path (`../x`, `a/b`, `/abs`) or a hidden name (thecore_generators#34, GEN-010).
      PLAIN_ATOM_NAME = /\A[a-zA-Z0-9][\w.-]*\z/

      module_function

      # Returns the absolute ATOM directory for placement, or nil for
      # host-app context.
      #
      # `atom_name`, when present (a generator's `--atom=NAME` option), is an
      # explicit override that skips `cwd`-based detection entirely and is
      # resolved as `<app_root>/vendor/submodules/<atom_name>` instead — this
      # is what lets `--atom=NAME` work "from anywhere", independent of `cwd`.
      # `app_root` is the generator's own (pre-override) `destination_root`:
      # for a real `rails generate` invocation that is already
      # `Rails::Command.root` (see rails/commands/generate/generate_command.rb),
      # and in tests it's whatever `Rails::Generators::TestCase` configured as
      # `destination_root` — either way it's the correct anchor without this
      # module needing its own notion of "the app root".
      def atom_dir_for(cwd:, app_root:, atom_name: nil)
        atom_name = atom_name.to_s.strip
        return resolve_named_atom(app_root, atom_name) unless atom_name.empty?

        resolve_cwd_atom(cwd, app_root)
      end

      # Walks up from `dir` until the immediate parent directory is
      # `vendor/submodules` — that child is the ATOM root. Mirrors
      # workspaceContext.js's `atomRootOf`. Returns nil if `dir` is not
      # inside a `vendor/submodules/<atom>/` tree at all.
      def atom_root_of(dir)
        current = File.expand_path(dir.to_s)

        loop do
          parent = File.dirname(current)
          return nil if parent == current # reached the filesystem root

          if File.basename(parent) == "submodules" && File.basename(File.dirname(parent)) == "vendor"
            return current
          end

          current = parent
        end
      end

      # Ported from workspaceContext.js's `hasGemspec`: an ATOM directory is
      # valid when it contains `<dirname>.gemspec` or, since gem names can't
      # contain dashes, the dash-to-underscore variant of it.
      def gemspec_path_for(atom_dir)
        atom_name = File.basename(atom_dir)

        [atom_name, atom_name.tr("-", "_")].each do |candidate|
          path = File.join(atom_dir, "#{candidate}.gemspec")
          return path if File.exist?(path)
        end

        nil
      end

      def valid_atom_dir?(atom_dir)
        File.directory?(atom_dir) && !gemspec_path_for(atom_dir).nil?
      end

      # Every valid ATOM directory under `<app_root>/vendor/submodules/`,
      # deterministically (alphabetically) ordered. Used by
      # Thecore::CheckPractices to scan the host app plus every ATOM in one
      # pass when no `--atom=NAME` is given.
      def all_atom_dirs(app_root)
        submodules_dir = File.join(app_root.to_s, "vendor", "submodules")
        return [] unless File.directory?(submodules_dir)

        Dir.children(submodules_dir).sort.filter_map do |name|
          atom_dir = File.join(submodules_dir, name)
          atom_dir if valid_atom_dir?(atom_dir)
        end
      end

      # Where does `app/models/<class_name>.rb` actually live? Used by
      # Thecore::Generators::AssociationWiring to tell whether a
      # `references` column's target model sits in the same app/ATOM as the
      # generator invocation (destination_root, after AtomAware's own
      # redirection) or a different one entirely — the cross-boundary case
      # from docs/adr/0003-migration-driven-inverse-association-wiring.md in
      # the thecore repo, where the generator still writes the concern but
      # only logs the gemspec/Gemfile dependency a human needs to add.
      #
      # Searches the host app's own app/models first, then every valid ATOM
      # under vendor/submodules/ (deterministically, alphabetically).
      # Returns the absolute app/ATOM root the model was found under, or nil
      # when it isn't found anywhere (e.g. the target model doesn't exist
      # yet) — callers should treat "not found" as "assume same app/ATOM"
      # rather than erroring, since this is a best-effort lookup, not a
      # requirement.
      def model_root_for(class_name:, app_root:)
        file_name = "#{class_name.to_s.underscore}.rb"
        app_root = app_root.to_s

        return app_root if File.exist?(File.join(app_root, "app", "models", file_name))

        submodules_dir = File.join(app_root, "vendor", "submodules")
        return nil unless File.directory?(submodules_dir)

        Dir.children(submodules_dir).sort.each do |name|
          atom_dir = File.join(submodules_dir, name)
          next unless valid_atom_dir?(atom_dir)
          return atom_dir if File.exist?(File.join(atom_dir, "app", "models", file_name))
        end

        nil
      end

      class << self
        private

        def resolve_named_atom(app_root, atom_name)
          candidate = File.join(app_root.to_s, "vendor", "submodules", atom_name)
          return candidate if atom_name.match?(PLAIN_ATOM_NAME) && valid_atom_dir?(candidate)

          raise Thor::Error,
            "No ATOM named '#{atom_name}' found at #{candidate} " \
            "(expected a #{atom_name}.gemspec or #{atom_name.tr('-', '_')}.gemspec inside it)."
        end

        # A cwd-detected ATOM only counts when it belongs to the app being
        # generated into: it must be `app_root` itself (e.g. an engine's own
        # bin/rails, whose destination_root is already the ATOM) or live
        # inside it. For a real `rails generate` the app root is always an
        # ancestor of cwd, so this never changes the normal outcome — but
        # when `app_root` itself sits *inside* some `vendor/submodules/<x>/`
        # tree (an ATOM's own test/dummy app, or a gem checked out as a
        # submodule of a host app and running its own generator tests with
        # a tmp destination_root), walking up from cwd would otherwise find
        # that enclosing <x> and redirect every file *out of* app_root into
        # it. See docs/agents/model-and-migration-generators.md, WorkspaceContext.
        def resolve_cwd_atom(cwd, app_root)
          candidate = atom_root_of(cwd)
          return nil unless candidate
          return nil unless within_app_root?(candidate, app_root)

          unless valid_atom_dir?(candidate)
            raise Thor::Error,
              "#{candidate} is under vendor/submodules/ but has no gemspec - " \
              "not a valid Thecore ATOM."
          end

          candidate
        end

        def within_app_root?(candidate, app_root)
          return true if app_root.to_s.empty?

          root = File.expand_path(app_root.to_s)
          candidate == root || candidate.start_with?("#{root}/")
        end
      end
    end
  end
end
