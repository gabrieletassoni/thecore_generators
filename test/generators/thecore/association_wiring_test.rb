require "test_helper"
require "generators/thecore/migration/migration_generator"
require "generators/thecore/model/model_generator"
require "support/redirected_db_migrate_path"
require "fileutils"
require "minitest/mock"

# Association wiring (ADR 0003 in the thecore repo, Behaviour inventory GEN-015..GEN-023):
# `references`/`belongs_to` columns of the migration being generated get their inverse
# (`has_many`/`has_one`) written into a generator-owned concern of the target model, registered in
# `config.to_prepare`.
#
# Generator instances are built directly (not `run_generator`), since both
# Thecore::Generators::MigrationGenerator and ModelGenerator (which creates its migration through a
# different inherited `create_migration_file`) are exercised here.
class Thecore::Generators::AssociationWiringTest < Rails::Generators::TestCase
  include RedirectedDbMigratePath

  destination File.expand_path("../../../tmp/generator_test/association_wiring", __dir__)

  setup :prepare_destination
  # The target model the references point at (GEN-019: a target found nowhere is not wired).
  setup { write_model("post") }

  AFTER_INITIALIZE = "config/initializers/after_initialize.rb".freeze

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

  # The body of the file's `config.to_prepare do ... end` block.
  def to_prepare_block(content)
    content[/^( *)config\.to_prepare do\n(.*?)^\1end\n/m, 2] or flunk("no config.to_prepare block in:\n#{content}")
  end

  test "GEN-015 the inverse side is written into a generator-owned concern, registered in to_prepare" do
    generate_migration("AddPostRefToComments", "post:references")

    assert_file concern_path("post") do |content|
      assert content.start_with?(Thecore::Generators::AssociationWiring::HEADER_COMMENT)
      assert_match(/maintained by thecore_generators/, content)
      assert_match(/Do not hand-edit the generated section/, content)
      assert_match(/^module ConcernPost\n  extend ActiveSupport::Concern\n\n  included do\n    has_many :comments\n  end\nend\n\z/, content)
    end
    assert_file AFTER_INITIALIZE do |content|
      assert_equal <<~RUBY, content
        Rails.application.configure do
            config.after_initialize do
            end
            config.to_prepare do
                Post.send(:include, ConcernPost)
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
    assert_file AFTER_INITIALIZE do |content|
      assert_equal 1, content.scan("Post.send(:include, ConcernPost)").size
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
    atom_a = File.join(destination_root, "vendor", "submodules", "atom_a")
    atom_b = File.join(destination_root, "vendor", "submodules", "atom_b")
    FileUtils.mkdir_p(atom_a)
    FileUtils.touch(File.join(atom_a, "atom_a.gemspec"))
    FileUtils.mkdir_p(atom_b)
    FileUtils.touch(File.join(atom_b, "atom_b.gemspec"))
    FileUtils.rm(File.join(destination_root, "app", "models", "post.rb"))
    write_model("post", atom_b)

    gen = Dir.chdir(atom_a) { build_migration_generator(["AddPostRefToComments", "post:references"]) }
    stub_non_interactive!(gen)
    output = Dir.chdir(atom_a) { invoke!(gen) }

    assert_file File.join(atom_a, "config/initializers/concern_post.rb"), /has_many :comments/
    assert_file File.join(atom_a, AFTER_INITIALIZE), /Post\.send\(:include, ConcernPost\)/
    assert_no_file File.join(atom_b, "config/initializers/concern_post.rb")
    assert_no_file File.join(atom_b, AFTER_INITIALIZE)
    assert_match(/dependency\s+Cross-boundary reference: Post lives in atom_b, but the generated concern was written into atom_a/, output)
    assert_match(/Add a gem dependency in this ATOM's gemspec, e\.g\.: spec\.add_dependency "atom_b"/, output)

    # Host app to ATOM.
    output = generate_migration("AddPostRefToLikes", "post:references")
    assert_match(%r{Add a Gemfile dependency in the host app, e\.g\.: gem "atom_b", path: "vendor/submodules/atom_b"}, output)
    assert_file concern_path("post"), /has_many :likes/
  end

  test "GEN-020 a target in the same app logs no cross-boundary dependency" do
    output = generate_migration("AddPostRefToComments", "post:references")

    refute_match(/Cross-boundary/, output)
  end

  test "GEN-022 new registrations run in config.to_prepare, at boot and after every reload" do
    generate_migration("AddPostRefToComments", "post:references")

    assert_file AFTER_INITIALIZE do |content|
      assert_equal "        Post.send(:include, ConcernPost)\n", to_prepare_block(content)
      after_initialize_block = content[/config\.after_initialize do\n(.*?)^ *end\n/m, 1]
      assert_equal "", after_initialize_block
    end
  end

  test "GEN-022 a registration already in after_initialize keeps working and is not repeated" do
    FileUtils.mkdir_p(File.join(destination_root, "config", "initializers"))
    File.write(File.join(destination_root, AFTER_INITIALIZE), <<~RUBY)
      Rails.application.configure do
          config.after_initialize do
              Post.send(:include, ConcernPost)
          end
      end
    RUBY
    before = File.read(File.join(destination_root, AFTER_INITIALIZE))

    generate_migration("AddPostRefToComments", "post:references")

    assert_equal before, File.read(File.join(destination_root, AFTER_INITIALIZE))
  end

  test "GEN-023 the to_prepare block is added to an after_initialize.rb written by the other generators, at its indentation" do
    FileUtils.mkdir_p(File.join(destination_root, "config", "initializers"))
    # The ATOM generator's file: two-space indentation, a comment inside the block.
    File.write(File.join(destination_root, AFTER_INITIALIZE), <<~RUBY)
      Rails.application.configure do
        config.after_initialize do
          # require "root_actions/tcp_debug"
        end
      end
    RUBY

    generate_migration("AddPostRefToComments", "post:references")

    assert_file AFTER_INITIALIZE do |content|
      assert_equal <<~RUBY, content
        Rails.application.configure do
          config.after_initialize do
            # require "root_actions/tcp_debug"
          end
          config.to_prepare do
            Post.send(:include, ConcernPost)
          end
        end
      RUBY
    end

    write_model("tag")
    generate_migration("AddTagRefToComments", "tag:references")
    assert_file AFTER_INITIALIZE do |content|
      assert_equal 1, content.scan("config.to_prepare do").size
      assert_equal "    Tag.send(:include, ConcernTag)\n    Post.send(:include, ConcernPost)\n", to_prepare_block(content)
    end
  end
end
