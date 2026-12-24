# frozen_string_literal: true

require 'bundler'
require 'generators/thecore/repo_files'
require 'generators/thecore/workspace_context'

module Thecore
  module Generators
    # The gems a host app's bundle resolves, read from its lock as data: nothing is loaded.
    module HostBundle
      # The alternative lock `thecore-workspace link` writes, there only while an ATOM is linked, wins over
      # the app's own.
      LOCKS = ["#{RepoFiles::WORKSPACE_GEMFILE}.lock", 'Gemfile.lock'].freeze

      module_function

      # { name => the names of its dependencies }, empty for an app without a lock.
      def gems(app_root)
        lock = LOCKS.map { |name| File.join(app_root.to_s, name) }.find { |path| File.exist?(path) }
        return {} unless lock

        specs(lock).to_h { |spec| [spec.name, spec.dependencies.map(&:name)] }
      end

      # The gems a lock resolves (Bundler::LazySpecification). Bundler places a PATH block's source from the
      # running bundle's root, and raises GemfileNotFound outside one, where `thecore-atom` runs: here only the
      # gems matter, so the block is read as a gem server's without a server.
      def specs(lock)
        Bundler::LockfileParser.new(File.read(lock).gsub(/^PATH\r?\n(?:  (?!specs:)\S.*\n)*/, "GEM\n")).specs
      end

      # The Workspace's ATOMs the app uses, directly or through another gem: what
      # Thecore::CheckPractices scans with the app. The other ones are other apps' business.
      def atom_dirs(app_root)
        bundled = gems(app_root)
        WorkspaceContext.all_atom_dirs(app_root).select do |atom_dir|
          bundled.key?(WorkspaceContext.gem_name_of(atom_dir))
        end
      end
    end
  end
end
