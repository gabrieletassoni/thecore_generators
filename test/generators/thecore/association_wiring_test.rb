require "test_helper"
require "generators/thecore/migration/migration_generator"
require "generators/thecore/model/model_generator"
require "support/redirected_db_migrate_path"
require "fileutils"
require "minitest/mock"
require "open3"
require "tmpdir"

# Association wiring (ADR 0003 in the thecore repo, Behaviour inventory GEN-015..GEN-023):
# `references`/`belongs_to` columns of the migration being generated get their inverse
# (`has_many`/`has_one`) written into a generator-owned concern of the target model, registered in
# the `model_concerns` initializer of the app's class or the ATOM's engine (GEN-022, GEN-023).
#
# Generator instances are built directly (not `run_generator`), since both
# Thecore::Generators::MigrationGenerator and ModelGenerator (which creates its migration through a
# different inherited `create_migration_file`) are exercised here.
class Thecore::Generators::AssociationWiringTest < Rails::Generators::TestCase
  include RedirectedDbMigratePath

  destination File.expand_path("../../../tmp/generator_test/association_wiring/apps/host", __dir__)

  setup :prepare_destination
  # The target model the references point at (GEN-019: a target found nowhere is not wired).
  setup { write_model("post") }

  AFTER_INITIALIZE = "config/initializers/after_initialize.rb".freeze
  APPLICATION = "config/application.rb".freeze

  # The host app's class, as `rails new` writes it.
  setup do
    write_file(APPLICATION, <<~RUBY)
      require_relative "boot"

      module Backend
        class Application < Rails::Application
          config.load_defaults 8.1
        end
      end
    RUBY
  end

  def write_file(path, content)
    full_path = File.join(destination_root, path)
    FileUtils.mkdir_p(File.dirname(full_path))
    File.write(full_path, content)
  end

  def write_model(name, root = destination_root)
    path = File.join(root, "app", "models", "#{name}.rb")
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "class #{name.camelize} < ApplicationRecord\nend\n")
  end

  # `--flags` go in the options array: Thor drops them from the arguments array.
  def build_generator(klass, args, config = {})
    options, arguments = args.partition { |arg| arg.start_with?("--") }
    klass.new(arguments, options, config.reverse_merge(destination_root: destination_root))
  end

  def build_migration_generator(args, config = {})
    build_generator(Thecore::Generators::MigrationGenerator, args, config)
  end

  def build_model_generator(args, config = {})
    build_generator(Thecore::Generators::ModelGenerator, args, config)
  end

  def stub_interactive_answer!(generator, answer)
    generator.define_singleton_method(:interactive_association_prompt?) { true }
    generator.define_singleton_method(:ask) { |*_args| answer }
  end

  def stub_non_interactive!(generator)
    generator.define_singleton_method(:interactive_association_prompt?) { false }
    generator.define_singleton_method(:ask) { |*_args| flunk("ask must not be called in non-interactive mode") }
  end

  def invoke!(generator)
    capture(:stdout) { generator.invoke_all }
  end

  def generate_migration(*args)
    gen = build_migration_generator(args)
    stub_non_interactive!(gen)
    invoke!(gen)
  end

  def concern_path(target)
    "config/initializers/concern_#{target}.rb"
  end

  test "GEN-015 the inverse side is written into a generator-owned concern, registered in the app's class" do
    generate_migration("AddPostRefToComments", "post:references")

    assert_file concern_path("post") do |content|
      assert content.start_with?(Thecore::Generators::AssociationWiring::HEADER_COMMENT)
      assert_match(/maintained by thecore_generators/, content)
      assert_match(/Do not hand-edit the generated section/, content)
      assert_match(/^module MainAppConcernPost\n  extend ActiveSupport::Concern\n\n  included do\n    has_many :comments\n  end\nend\n\z/, content)
    end
    assert_no_file AFTER_INITIALIZE
    assert_file APPLICATION do |content|
      assert_equal <<~RUBY, content
        require_relative "boot"

        module Backend
          # The Rails application.
          class Application < Rails::Application
            config.load_defaults 8.1

            # Concerns on models, at boot and after every development code reload (thecore ADR 0020).
            # Keep it the last initializer: the ones declared after it would wait for it too.
            initializer 'main_app.model_concerns', after: 'thecore_backend_commons.default_modules' do |app|
              app.config.to_prepare do
                Post.include MainAppConcernPost
              end
            end
          end
        end
      RUBY
    end
  end

  test "GEN-016 later references add lines newest first, never duplicates" do
    generate_migration("AddPostRefToComments", "post:references")
    generate_migration("AddPostRefToLikes", "post:references")
    output = generate_migration("AddPostRefToComments", "post:references")

    assert_file concern_path("post") do |content|
      assert_match(/  included do\n    has_many :likes\n    has_many :comments\n  end/, content)
    end
    assert_equal 1, Dir.glob(File.join(destination_root, "config/initializers/concern_*.rb")).size
    assert_file APPLICATION do |content|
      assert_equal 1, content.scan("Post.include MainAppConcernPost").size
    end
    assert_match(%r{skip\s+config/initializers/concern_post\.rb already has `has_many :comments`}, output)
  end

  test "GEN-017 the owning name comes from the table; belongs_to is a reference; --no-migration wires nothing" do
    write_model("owner")
    generate_migration("AddPostToQux", "post:references")
    generate_migration("AddOwnerToQux", "owner:belongs_to")

    assert_file concern_path("post"), /has_many :quxes/
    assert_file concern_path("owner"), /has_many :quxes/

    gen = build_model_generator(["Rec2", "post:references", "--no-migration"])
    stub_non_interactive!(gen)
    invoke!(gen)
    assert_file concern_path("post") do |content|
      refute_match(/rec2s/, content)
    end
  end

  test "GEN-017 rails generate model wires the inverse through its own create_migration_file" do
    gen = build_model_generator(["Comment", "post:references"])
    stub_non_interactive!(gen)
    invoke!(gen)

    assert_file concern_path("post"), /has_many :comments/
  end

  test "GEN-018 without a TTY the cardinality defaults to has_many, never prompting" do
    generate_migration("AddPostRefToComments", "post:references")

    assert_file concern_path("post"), /has_many :comments/
  end

  test "GEN-018 --non-interactive forces has_many even when stdin and stdout are TTYs" do
    gen = build_migration_generator(["AddPostRefToComments", "post:references", "--non-interactive"])
    gen.define_singleton_method(:ask) { |*_args| flunk("ask must not be called with --non-interactive") }

    assert gen.options[:non_interactive]
    # A real TTY on both sides (stubbed where the check reads it: capture replaces $stdout).
    Thecore::Generators::TtyDetection.stub(:real_tty?, true) { invoke!(gen) }

    assert_file concern_path("post"), /has_many :comments/
  end

  test "GEN-018 interactively it asks: has_many, has_one or skip" do
    asked = nil
    gen = build_migration_generator(["AddPostRefToComments", "post:references"])
    gen.define_singleton_method(:interactive_association_prompt?) { true }
    gen.define_singleton_method(:ask) do |question, **opts|
      asked = [question, opts]
      "has_one"
    end
    invoke!(gen)

    assert_equal ["Inverse association on Post for this reference (has_many/has_one/skip)?",
                  { default: "has_many", limited_to: %w[has_many has_one skip] }], asked
    assert_file concern_path("post") do |content|
      assert_match(/has_one :comment$/, content)
      refute_match(/has_many/, content)
    end

    prepare_destination
    write_model("post")
    gen = build_migration_generator(["AddPostRefToComments", "post:references"])
    stub_interactive_answer!(gen, "skip")
    invoke!(gen)
    assert_no_file concern_path("post")
    assert_no_file AFTER_INITIALIZE
  end

  test "GEN-019 a polymorphic reference is skipped with a status line" do
    output = build_model_generator(["Comment", "commentable:references{polymorphic}"]).then do |gen|
      stub_non_interactive!(gen)
      invoke!(gen)
    end

    assert_no_file concern_path("commentable")
    assert_no_file AFTER_INITIALIZE
    assert_match(/skip\s+commentable is polymorphic: write the inverse association by hand on each owner model, e\.g\. `has_many :comments, as: :commentable`/,
                 output)
  end

  test "GEN-019 a reference to a model found nowhere writes nothing and names the association to add later" do
    output = generate_migration("AddOwnerToQux", "owner:belongs_to")

    assert_no_file concern_path("owner")
    assert_no_file AFTER_INITIALIZE
    assert_match(%r{skip\s+Owner is not in app/models of this app or of any ATOM: nothing written\. Once it exists, add `has_many :quxes` to it \(or run this generator again\)},
                 output)
  end

  test "GEN-020 cross-boundary: the concern is written where the generator ran, the dependency only logged" do
    # Two ATOMs of the Workspace the host app (destination_root, <ws>/apps/host) belongs to.
    atoms = File.join(File.dirname(destination_root, 2), "atoms")
    FileUtils.rm_rf(atoms)
    atom_a = File.join(atoms, "atom_a")
    atom_b = File.join(atoms, "atom_b")
    FileUtils.mkdir_p(atom_a)
    FileUtils.touch(File.join(atom_a, "atom_a.gemspec"))
    write_file("../../atoms/atom_a/lib/atom_a/engine.rb", "module AtomA\n  class Engine < ::Rails::Engine\n  end\nend\n")
    FileUtils.mkdir_p(atom_b)
    FileUtils.touch(File.join(atom_b, "atom_b.gemspec"))
    FileUtils.rm(File.join(destination_root, "app", "models", "post.rb"))
    write_model("post", atom_b)

    gen = Dir.chdir(atom_a) { build_migration_generator(["AddPostRefToComments", "post:references"]) }
    stub_non_interactive!(gen)
    output = Dir.chdir(atom_a) { invoke!(gen) }

    assert_file File.join(atom_a, "config/initializers/concern_post.rb"), /has_many :comments/
    assert_file File.join(atom_a, "lib/atom_a/engine.rb"),
                /initializer 'atom_a\.model_concerns'.*\n.*to_prepare do\n +Post\.include AtomAConcernPost\n/
    assert_no_file File.join(atom_b, "config/initializers/concern_post.rb")
    assert_no_file File.join(atom_b, AFTER_INITIALIZE)
    assert_match(/dependency\s+Cross-boundary reference: Post lives in atom_b, but the generated concern was written into atom_a/, output)
    assert_match(/Add a gem dependency in this ATOM's gemspec, e\.g\.: spec\.add_dependency "atom_b"/, output)

    # Host app to ATOM.
    output = generate_migration("AddPostRefToLikes", "post:references")
    assert_match(/Add a Gemfile dependency in the host app, e\.g\.: gem "atom_b", "~> X\.Y" \(thecore-workspace link atom_b tries it from the Workspace's checkout/, output)
    assert_file concern_path("post"), /has_many :likes/
  end

  test "GEN-020 a target in the same app logs no cross-boundary dependency" do
    output = generate_migration("AddPostRefToComments", "post:references")

    refute_match(/Cross-boundary/, output)
  end

  test "GEN-022 the registration survives a code reload and leaves the target's defaults alone" do
    generate_migration("AddPostRefToComments", "post:references")

    assert_equal({ "defaults" => %w[default_modules model_concerns], "boot" => ["comments"], "rebuilt" => true,
                   "reloaded" => ["comments"] }, boot_and_reload)
  end

  test "GEN-082 an app and an ATOM referencing the same model boot together, both associations present" do
    write_atom("vehicle_registry")
    generate_migration("AddPostRefToComments", "post:references")
    generate_migration("AddPostRefToLikes", "post:references", "--atom=vehicle_registry")

    assert_file concern_path("post"), /^module MainAppConcernPost$/
    assert_file File.join(atoms_dir, "vehicle_registry", concern_path("post")), /^module VehicleRegistryConcernPost$/
    assert_equal [%w[comments likes]] * 2, boot_and_reload("vehicle_registry").values_at("boot", "reloaded")
  end

  test "GEN-082 two ATOMs referencing the same model boot together, both associations present" do
    write_atom("vehicle_registry")
    write_atom("fuel")
    generate_migration("AddPostRefToComments", "post:references", "--atom=fuel")
    generate_migration("AddPostRefToLikes", "post:references", "--atom=vehicle_registry")

    assert_equal [%w[comments likes]] * 2, boot_and_reload("vehicle_registry", "fuel").values_at("boot", "reloaded")
  end

  test "GEN-082 the owner is the gem's name, whatever the ATOM's folder; other characters are word breaks" do
    write_atom("fuel_cards", folder: "fuel-cards")
    write_atom("fuel-tax.v2", folder: "fuel-tax.v2")
    generate_migration("AddPostRefToComments", "post:references", "--atom=fuel-cards")
    generate_migration("AddPostRefToLikes", "post:references", "--atom=fuel-tax.v2")

    assert_file File.join(atoms_dir, "fuel-cards", concern_path("post")), /^module FuelCardsConcernPost$/
    assert_file File.join(atoms_dir, "fuel-tax.v2", concern_path("post")), /^module FuelTaxV2ConcernPost$/
  end

  test "GEN-082 owner and target can't be read two ways: vehicle + RegistryPost, vehicle_registry + Post" do
    write_atom("vehicle")
    write_atom("vehicle_registry")
    write_model("registry_post")
    generate_migration("AddRefToComments", "registry_post:references", "--atom=vehicle")
    generate_migration("AddRefToLikes", "post:references", "--atom=vehicle_registry")

    assert_file File.join(atoms_dir, "vehicle", concern_path("registry_post")), /^module VehicleConcernRegistryPost$/
    assert_file File.join(atoms_dir, "vehicle_registry", concern_path("post")), /^module VehicleRegistryConcernPost$/
  end

  test "GEN-082 a namespaced target gives a flat module, which needs no other constant" do
    write_file("app/models/registry/vehicle.rb", "class Registry::Vehicle < ApplicationRecord\nend\n")
    generate_migration("AddRefToTrips", "registry/vehicle:references")

    assert_file concern_path("registry/vehicle"), /^module MainAppConcernRegistryVehicle$/
    assert_file APPLICATION, /^ +Registry::Vehicle\.include MainAppConcernRegistryVehicle$/
  end

  test "GEN-083 a file an older release wrote keeps its module: the line is added there, registered once" do
    write_file(concern_path("post"), old_concern("ConcernPost"))
    write_file(APPLICATION, "class Application < Rails::Application\n  initializer \"main_app.model_concerns\" do |app|\n    " \
                            "app.config.to_prepare do\n      Post.include ConcernPost\n    end\n  end\nend\n")
    application = File.read(File.join(destination_root, APPLICATION))

    generate_migration("AddPostRefToLikes", "post:references")
    output = generate_migration("AddPostRefToComments", "post:references")

    assert_file concern_path("post"), old_concern("ConcernPost").sub("included do\n", "included do\n    has_many :likes\n")
    assert_file APPLICATION, application
    assert_match(/already has `has_many :comments`/, output)
    assert_equal [%w[comments likes]] * 2, boot_and_reload.values_at("boot", "reloaded")
  end

  test "GEN-083 the module registered is the one the file defines, a renamed or nested one included" do
    write_file(concern_path("post"), old_concern("Shop::PostConcern"))
    generate_migration("AddPostRefToLikes", "post:references")
    assert_file APPLICATION, /^ +Post\.include Shop::PostConcern$/

    write_file(concern_path("post"), "module Shop\n#{old_concern('PostSides').gsub(/^(?=.)/, '  ')}end\n")
    generate_migration("AddPostRefToStars", "post:references")
    assert_file APPLICATION, /^ +Post\.include Shop::PostSides$/
  end

  test "GEN-083 a file with no concern in it is left to a person: nothing written nor registered" do
    write_file(concern_path("post"), "Post.class_eval { has_many :comments }\n")
    application = File.read(File.join(destination_root, APPLICATION))

    output = generate_migration("AddPostRefToLikes", "post:references")

    assert_file concern_path("post"), "Post.class_eval { has_many :comments }\n"
    assert_file APPLICATION, application
    assert_match(%r{skip +config/initializers/concern_post\.rb defines no module with an `included do` block: add `has_many :likes` to Post by hand}, output)
  end

  test "GEN-022 a registration already in after_initialize.rb is not repeated" do
    before = "Rails.application.configure do\n  config.after_initialize do\n    Post.send(:include, ConcernPost)\n  end\nend\n"
    write_file(AFTER_INITIALIZE, before)
    write_file(concern_path("post"), old_concern("ConcernPost"))
    application = File.read(File.join(destination_root, APPLICATION))

    generate_migration("AddPostRefToComments", "post:references")

    assert_equal before, File.read(File.join(destination_root, AFTER_INITIALIZE))
    assert_equal application, File.read(File.join(destination_root, APPLICATION))
  end

  test "GEN-023 a second target joins the initializer, a hand-written one included" do
    write_file(APPLICATION, <<~RUBY)
      class Application < ::Rails::Application
        initializer 'shop.model_concerns', after: 'thecore_backend_commons.default_modules' do |app|
          # Order matters.
          app.config.to_prepare do
            User.include ShopUser
          end
        end
      end
    RUBY
    write_model("tag")

    generate_migration("AddPostRefToComments", "post:references")
    generate_migration("AddTagRefToComments", "tag:references")

    assert_file APPLICATION do |content|
      assert_equal 1, content.scan("to_prepare do").size
      assert_match(/to_prepare do\n      Tag\.include MainAppConcernTag\n      Post\.include MainAppConcernPost\n      User\.include ShopUser\n/, content)
    end
  end

  test "GEN-023 an ATOM's registration goes into its engine" do
    write_file("lib/acme/engine.rb", "module Acme\n  class Engine < ::Rails::Engine\n    isolate_namespace Acme\n  end\nend\n")
    FileUtils.rm(File.join(destination_root, APPLICATION))

    generate_migration("AddPostRefToComments", "post:references")

    assert_file "lib/acme/engine.rb" do |content|
      assert_match(/    isolate_namespace Acme\n\n    # Concerns.*\n.*\n    initializer 'host\.model_concerns', after:/, content)
      assert_match(/^        Post\.include HostConcernPost$/, content)
      assert Prism.parse(content).success?
    end
  end

  test "GEN-023 the initializer is recognised however it is written" do
    ["initializer('shop.model_concerns', after: 'x') do |app|\n    app.config.to_prepare do\n      User.include A\n    end\n  end",
     "initializer 'shop.model_concerns',\n              after: 'x' do |app|\n    app.config.to_prepare {\n      User.include A\n    }\n  end"].each do |initializer|
      write_file(APPLICATION, "class Application < Rails::Application\n  #{initializer}\nend\n")
      FileUtils.rm_f(File.join(destination_root, concern_path("post")))

      generate_migration("AddPostRefToComments", "post:references")

      assert_file APPLICATION, /to_prepare (do|\{)\n      Post\.include MainAppConcernPost\n      User\.include A\n/
    end
  end

  test "GEN-023 a class or a block on one line is left to a person, with the reason" do
    { "class Application < Rails::Application; end\n" => "config/application.rb: the class is on one line",
      "class Application < Rails::Application\n  initializer 'a.model_concerns' do |app|\n    app.config.to_prepare { User.include A }\n  end\nend\n" =>
        "has no to_prepare block on several lines" }.each do |source, reason|
      write_file(APPLICATION, source)

      output = generate_migration("AddPostRefToComments", "post:references")

      assert_file(APPLICATION) { |content| assert_equal source, content }
      assert_includes output, reason
      assert_includes output, "`Post.include MainAppConcernPost`"
    end
  end

  test "GEN-022 a registration with parentheses is not repeated" do
    source = "class Application < Rails::Application\n  initializer 'a.model_concerns' do |app|\n    app.config.to_prepare do\n      Post.include(MainAppConcernPost)\n    end\n  end\nend\n"
    write_file(APPLICATION, source)

    generate_migration("AddPostRefToComments", "post:references")

    assert_file(APPLICATION) { |content| assert_equal source, content }
  end

  test "GEN-023 with no class to register in, the line to add by hand is printed" do
    write_file(APPLICATION, "# empty\n")

    output = generate_migration("AddPostRefToComments", "post:references")

    assert_match(/skip +no Rails::Application or Rails::Engine class: add `Post\.include MainAppConcernPost`/, output)
    assert_file concern_path("post")
  end

  private

  # A concern file as the releases before 3.24.0 wrote it (GEN-083).
  def old_concern(name)
    "module #{name}\n  extend ActiveSupport::Concern\n\n  included do\n    has_many :comments\n  end\nend\n"
  end

  # The atoms/ of the Workspace the host app (destination_root, <ws>/apps/host) belongs to.
  def atoms_dir
    File.join(File.dirname(destination_root, 2), "atoms")
  end

  def write_atom(gem_name, folder: gem_name)
    root = "../../atoms/#{folder}"
    FileUtils.rm_rf(File.join(destination_root, root))
    write_file("#{root}/#{gem_name}.gemspec", "")
    write_file("#{root}/lib/#{gem_name}/engine.rb",
               "module #{gem_name.tr('-.', '__').camelize}\n  class Engine < ::Rails::Engine\n  end\nend\n")
  end

  # Boots the host app and the given ATOMs, as the generators left them, in a scratch app, then reloads
  # the code (test/fixtures/reload_probe).
  def boot_and_reload(*atoms)
    Dir.mktmpdir do |dir|
      FileUtils.cp_r("#{__dir__}/../../fixtures/reload_probe/.", dir)
      FileUtils.cp_r(File.join(destination_root, "config"), dir)
      FileUtils.mkdir_p("#{dir}/atoms")
      atoms.each { |atom| FileUtils.cp_r(File.join(atoms_dir, atom), "#{dir}/atoms") }
      FileUtils.touch("#{dir}/config/boot.rb") # required by application.rb; the probe has set Bundler up
      probe(dir)
    end
  end

  def probe(dir)
    out, status = Open3.capture2e({ "RAILS_ENV" => "development" }, "ruby", "#{dir}/probe.rb")
    assert status.success?, out
    # Not the last line: under CI's coverage SimpleCov prints its own summary at exit.
    JSON.parse(out.lines.grep(/\A\{/).last || flunk(out))
  end
end
