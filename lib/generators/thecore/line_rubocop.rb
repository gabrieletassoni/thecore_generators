# frozen_string_literal: true

require 'shellwords'
require 'tempfile'
require_relative 'repo_files'

module Thecore
  module Generators
    # The lint side of a new repo, on the ATOM CI line's rubocop base: the files it commits, which inherit
    # the base by URL, and the offline run that autocorrects it, which reads the base from this gem.
    # `kind` is :app or :atom.
    module LineRubocop
      # This gem's copy of the line's ci/rubocop.yml.
      BASE = File.join(RepoFiles::TEMPLATES, 'line_rubocop.yml')

      module_function

      # { path => content }. `--ignore-parent-exclusion` keeps the base's Exclude list working when the
      # repo sits inside another one's tree (a Workspace submodule).
      def files(kind)
        { '.rubocop.yml' => config(kind), '.rubocop' => "--ignore-parent-exclusion\n" }
      end

      # The line's base, inherited by URL (thecore ADR 0011). ATOMs also disable Gemspec/RequireMFA: the
      # line pushes to a private gem server with its API key.
      def config(kind, base: "#{RepoFiles::ATOM_CI_RAW}/ci/rubocop.yml")
        RepoFiles.render('rubocop.yml.erb', kind: kind, base: base)
      end

      # Yields the arguments of the `rubocop` run that autocorrects a new repo, from its root: its own
      # config with the base read from BASE, so nothing is downloaded. The file's name must not start with
      # `.rubocop`: rubocop then resolves the relative Exclude paths from the current directory, not from
      # the config's folder.
      def autocorrect(kind)
        Tempfile.create(['thecore_rubocop', '.yml']) do |file|
          file.write(config(kind, base: BASE))
          file.flush
          yield "-A --format quiet --config #{Shellwords.escape(file.path)}"
        end
      end
    end
  end
end
