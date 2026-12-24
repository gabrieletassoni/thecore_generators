# frozen_string_literal: true

require 'open3'
require 'generators/thecore/line_rubocop'

# A real new app and a real new ATOM in a scratch Workspace, linted whole as the line's lint job does. The
# test gives `workspace`, `destination_root` (the app), `write`, `runs` and `start`.
module WholeRepoLint
  # Lints the whole repo before the first generator and after each one, as the line's blocking job does:
  # a generator also changes files it didn't create (`config/application.rb`, `engine.rb`).
  def assert_stays_lint_clean(kind, repo, *options, runs: self.runs)
    ([nil] + runs).each do |run|
      capture(:stdout) { start(run.first, *run.drop(1), *options) } if run
      output, status = Thecore::Generators::LineRubocop.autocorrect(kind) do |arguments|
        rubocop(arguments.sub('-A ', '').sub('--format quiet', '--format offenses --format emacs'), chdir: repo)
      end
      assert status.success?, "#{run ? run.drop(1).join(' ') : 'the new repo'} left offences:\n#{output}"
    end
  end

  def command(env, *command, chdir: workspace)
    output, status = Open3.capture2e({ 'BUNDLE_GEMFILE' => Bundler.default_gemfile.to_s }.merge(env),
                                     *command, chdir: chdir)
    assert status.success?, output
  end

  # A real app, `rails new` with the App template, then autocorrected as the template does after its bundle.
  def new_app
    FileUtils.rm_rf(destination_root)
    FileUtils.mkdir_p(File.dirname(destination_root))
    command({ 'THECORE_APP_TEMPLATE_FORGE' => 'github', 'THECORE_APP_TEMPLATE_LICENCE' => 'MIT',
              'THECORE_APP_TEMPLATE_NON_INTERACTIVE' => '1', 'THECORE_APP_TEMPLATE_RUN_INSTALLERS' => 'false' },
            *%w[bundle exec rails new], destination_root, *%w[--database=postgresql --asset-pipeline=sprockets],
            *%w[--quiet --skip-bundle --skip-git -m], File.expand_path('../../lib/templates/app_template.rb', __dir__))
    Thecore::Generators::LineRubocop.autocorrect(:app) { |arguments| rubocop(arguments) }
  end

  # A real ATOM, next to the app in a Workspace's `atoms/`, with the dependency its actions need.
  def new_atom
    atoms = File.join(workspace, 'atoms')
    FileUtils.mkdir_p(atoms)
    write('Gemfile.lock', "GEM\n  remote: https://rubygems.org/\n  specs:\n    thecore_ui_rails_admin (3.30.0)\n")
    command({}, 'bundle', 'exec', Gem.ruby, '-I', File.expand_path('../../lib', __dir__),
            File.expand_path('../../exe/thecore-atom', __dir__), 'tcp_debugger', '--summary=TCP Debugger',
            '--description=TCP Debugger', '--author=Me', '--email=me@example.com', '--forge=github',
            '--url=https://example.com/tcp_debugger', '--with=thecore_ui_rails_admin',
            '--lockfile=../apps/shop/Gemfile.lock', '--non-interactive', chdir: atoms)
    File.join(atoms, 'tcp_debugger')
  end

  def rubocop(arguments, chdir: destination_root)
    Open3.capture2e({ 'BUNDLE_GEMFILE' => Bundler.default_gemfile.to_s }, "bundle exec rubocop #{arguments}",
                    chdir: chdir)
  end
end
