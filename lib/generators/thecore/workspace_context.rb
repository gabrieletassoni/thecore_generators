require "thor/error"

module Thecore
  module Generators
    # Where the ATOMs a host app's generators can target live, in the Thecore Workspace layout
    # (thecore_devcontainer spec 2): host apps under `<workspace>/apps/` (ticket worktrees under
    # `<workspace>/worktrees/`), ATOMs under `<workspace>/atoms/`, one checkout each, shared by every
    # app, and ATOM ticket worktrees under `<workspace>/worktrees/` too. A Ruby port of
    # thecore_code_extension's workspaceContext.js gemspec-presence detection, resolved from the
    # invoking process's `Dir.pwd` (or an explicit `--atom=NAME`), since a terminal has no clicked
    # folder (ADR 0002 in thecore). Since #57 nothing here knows `vendor/submodules`.
    #
    # A generator only ever needs one thing from this module: the absolute ATOM directory to redirect
    # file placement to, or `nil` for plain host-app context (Rails' own placement, relative to
    # `destination_root`, the app root for a real `rails generate`).
    module WorkspaceContext
      ATOMS_FOLDER = "atoms".freeze
      WORKTREES_FOLDER = "worktrees".freeze
      # The folders of a Workspace that hold a host app's Rails root.
      APP_FOLDERS = ["apps", WORKTREES_FOLDER].freeze

      # What `--atom=NAME` accepts: a directory name directly under the Workspace's atoms/ (or an ATOM's
      # worktree under worktrees/), never a path (`../x`, `a/b`, `/abs`) or a hidden name
      # (thecore_generators#34, GEN-010).
      PLAIN_ATOM_NAME = /\A[a-zA-Z0-9][\w.-]*\z/

      module_function

      # The Workspace's `atoms/` folder for a host app at `app_root` (`<workspace>/apps/<app>` or
      # `<workspace>/worktrees/<name>`), or nil when the app isn't in a Workspace.
      def atoms_dir(app_root)
        root = File.expand_path(app_root.to_s)
        return nil unless APP_FOLDERS.include?(File.basename(File.dirname(root)))

        File.join(File.dirname(root, 2), ATOMS_FOLDER)
      end

      # Returns the absolute ATOM directory for placement, or nil for host-app context.
      #
      # `atom_name`, when present (a generator's `--atom=NAME`), is an explicit override that skips
      # `cwd`-based detection and is resolved as `<workspace>/atoms/<atom_name>`, else as the ATOM
      # worktree `<workspace>/worktrees/<atom_name>`, so `--atom=NAME` works "from anywhere".
      # `app_root` is the generator's own (pre-override) `destination_root`: `Rails::Command.root` for a
      # real `rails generate`, the TestCase's destination in tests.
      def atom_dir_for(cwd:, app_root:, atom_name: nil)
        atom_name = atom_name.to_s.strip
        return resolve_named_atom(app_root, atom_name) unless atom_name.empty?

        resolve_cwd_atom(cwd, app_root)
      end

      # Walks up from `dir` until the immediate parent directory is an `atoms/` folder, or a `worktrees/`
      # one whose child is an ATOM's worktree (it has a gemspec; an app's has none): that child is the
      # ATOM root. Returns nil if `dir` is in neither.
      def atom_root_of(dir)
        current = File.expand_path(dir.to_s)

        loop do
          parent = File.dirname(current)
          return nil if parent == current # reached the filesystem root
          return current if File.basename(parent) == ATOMS_FOLDER || atom_worktree?(current)

          current = parent
        end
      end

      # Ported from workspaceContext.js's `hasGemspec`: an ATOM directory is valid when it contains
      # `<dirname>.gemspec` or, since gem names can't contain dashes, the dash-to-underscore variant. A
      # worktree's folder is named after its ticket (`<atom>-<ticket>`): there it is the only gemspec.
      def gemspec_path_for(atom_dir)
        atom_name = File.basename(atom_dir)

        [atom_name, atom_name.tr("-", "_")].each do |candidate|
          path = File.join(atom_dir, "#{candidate}.gemspec")
          return path if File.exist?(path)
        end

        worktree_gemspec(atom_dir)
      end

      # An ATOM's checkout under a Workspace's worktrees/.
      def atom_worktree?(dir)
        !worktree_gemspec(dir).nil?
      end

      def worktree_gemspec(dir)
        return unless File.basename(File.dirname(dir)) == WORKTREES_FOLDER
        return if File.exist?(File.join(dir, "config", "application.rb"))

        gemspecs = Dir.glob("*.gemspec", base: dir)
        File.join(dir, gemspecs.first) if gemspecs.one?
      end

      # The gem an ATOM directory holds, whatever the folder is called.
      def gem_name_of(atom_dir)
        File.basename(gemspec_path_for(atom_dir) || File.basename(atom_dir).tr("-", "_"), ".gemspec")
      end

      def valid_atom_dir?(atom_dir)
        File.directory?(atom_dir) && !gemspec_path_for(atom_dir).nil?
      end

      # Every valid ATOM directory of the app's Workspace, alphabetically. Empty outside a Workspace.
      def all_atom_dirs(app_root)
        dir = atoms_dir(app_root)
        return [] unless dir && File.directory?(dir)

        Dir.children(dir).sort.filter_map do |name|
          atom_dir = File.join(dir, name)
          atom_dir if valid_atom_dir?(atom_dir)
        end
      end

      # Where does `app/models/<class_name>.rb` actually live? Used by
      # Thecore::Generators::AssociationWiring to tell whether a `references` column's target model
      # sits in the same app/ATOM as the generator invocation or a different one (the cross-boundary
      # case of ADR 0003 in thecore, where the generator still writes the concern but only logs the
      # dependency a human needs to add).
      #
      # Searches the host app's own app/models first, then the ATOM being generated into (`atom_dir`,
      # which may be a worktree of one under atoms/), then every valid ATOM of the app's Workspace
      # (alphabetically). Returns the absolute app/ATOM root the model was found under, or nil when it
      # isn't found anywhere: AssociationWiring then wires nothing, since registering a missing constant
      # breaks the next boot (thecore_generators#35).
      def model_root_for(class_name:, app_root:, atom_dir: nil)
        file_name = "#{class_name.to_s.underscore}.rb"
        roots = [app_root.to_s, atom_dir, *all_atom_dirs(app_root)].compact

        roots.find { |root| File.exist?(File.join(root, "app", "models", file_name)) }
      end

      class << self
        private

        def resolve_named_atom(app_root, atom_name)
          dir = atoms_dir(app_root)
          unless dir
            raise Thor::Error,
              "No ATOM named '#{atom_name}': #{File.expand_path(app_root.to_s)} is not a host app of a Thecore " \
              "Workspace (<workspace>/apps/<app> or <workspace>/worktrees/<name>), so there is no atoms/ folder."
          end

          candidate = File.join(dir, atom_name)
          worktree = File.join(File.dirname(dir), WORKTREES_FOLDER, atom_name)
          if atom_name.match?(PLAIN_ATOM_NAME)
            return candidate if valid_atom_dir?(candidate)
            return worktree if atom_worktree?(worktree)
          end

          raise Thor::Error,
            "No ATOM named '#{atom_name}' found at #{candidate} " \
            "(expected a #{atom_name}.gemspec or #{atom_name.tr('-', '_')}.gemspec inside it). " \
            "No ATOM worktree at #{worktree} either."
        end

        # A cwd-detected ATOM only counts when it belongs to the app being generated into: it is
        # `app_root` itself (an engine's own bin/rails, whose destination_root is already the ATOM) or
        # an ATOM of the app's own Workspace, under atoms/ or worktrees/. For a real
        # `rails generate` this never changes the normal
        # outcome; when `app_root` sits somewhere else (a gem checked out under some `atoms/` folder
        # running its own generator tests with a tmp destination_root), walking up from cwd would
        # otherwise find that enclosing checkout and redirect every file out of app_root into it.
        def resolve_cwd_atom(cwd, app_root)
          candidate = atom_root_of(cwd)
          return nil unless candidate
          return nil unless belongs_to_app?(candidate, app_root)

          unless valid_atom_dir?(candidate)
            raise Thor::Error,
              "#{candidate} is under the Workspace's atoms/ but has no gemspec - " \
              "not a valid Thecore ATOM."
          end

          candidate
        end

        def belongs_to_app?(candidate, app_root)
          return true if app_root.to_s.empty?
          return true if candidate == File.expand_path(app_root.to_s)

          dir = atoms_dir(app_root)
          return false if dir.nil?

          [dir, File.join(File.dirname(dir), WORKTREES_FOLDER)].include?(File.dirname(candidate))
        end
      end
    end
  end
end
