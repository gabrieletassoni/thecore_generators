require "yaml"
require "generators/thecore/action_companion"
require "generators/thecore/locale_files"

module Thecore
  module Generators
    # Shared companion-file behavior for Thecore's own custom-action
    # generators: ensuring config/initializers/after_initialize.rb and
    # assets.rb exist and carry the right require/precompile line, and
    # writing the RailsAdmin action's locale entries. Introduced by
    # RootActionGenerator (thecore_generators#11) and reused as-is by
    # MemberActionGenerator (thecore_generators#12).
    #
    # Faithful Ruby port of the corresponding parts of thecore_code_extension's
    # addRootAction.js/addMemberAction.js: the after_initialize.rb/assets.rb
    # ensure-and-append logic, and the locale-entry merge behavior — broadened
    # per thecore_generators#11's acceptance criteria to write into every
    # *.yml file already present under the locales directory, not just
    # en.yml/it.yml (the JS original only ever touched those two).
    #
    # Deliberately duplicates (rather than shares) the after_initialize.rb
    # skeleton Thecore::Generators::AssociationWiring already writes — same
    # structure/anchor, so the two compose fine regardless of which one
    # happens to create the file first, but kept separate to avoid touching
    # already-shipped Phase 1 code for this ticket.
    module CompanionFiles
      AFTER_INITIALIZE_TEMPLATE = <<~RUBY.freeze
        # frozen_string_literal: true

        Rails.application.configure do
          config.after_initialize do
          end
        end
      RUBY

      ASSETS_TEMPLATE = <<~RUBY.freeze
        # frozen_string_literal: true

        # The JavaScript and CSS of the RailsAdmin actions, precompiled on their own: each action's view links
        # its pair.
      RUBY

      private

      # Renders the shared view/JS/SCSS companion trio for a RailsAdmin
      # custom action (root or member) into the workspace's fixed
      # app/views/rails_admin/main, app/assets/javascripts/rails_admin/actions,
      # and app/assets/stylesheets/rails_admin/actions directories — the same
      # relative paths regardless of ATOM vs host-app context (only the
      # action's own controller-config file, handled by the including
      # generator, is placed differently: lib/root_actions vs
      # config/root_actions, and similarly for member actions).
      # Requires "action.html.erb.tt"/"action.js.tt"/"action.scss.tt" to be
      # present in the including generator's own source_paths. Takes no
      # argument deliberately: the template bodies themselves read the
      # including generator's own `file_name` (via NamedBase) through the ERB
      # binding `template` evaluates them in, so a separate action-name
      # argument here would only rename the destination files while the
      # content inside kept using `file_name` — a silent name/content
      # mismatch. Callers needing a different action name for content must
      # get there via their own `file_name`, not a parameter to this method.
      def render_view_js_scss_companions!
        template "action.html.erb.tt", File.join("app/views/rails_admin/main", "#{file_name}.html.erb")
        template "action.js.tt", File.join("app/assets/javascripts/rails_admin/actions", "#{file_name}.js")
        template "action.scss.tt", File.join("app/assets/stylesheets/rails_admin/actions", "#{file_name}.scss")
      end

      # Ensures config/initializers/after_initialize.rb exists (creating it
      # from the skeleton above if absent) and that `require_line` is present
      # inside its `config.after_initialize do ... end` block — idempotently.
      def ensure_after_initialize_require!(require_line)
        path = "config/initializers/after_initialize.rb"
        full_path = File.join(destination_root, path)

        create_file(path, AFTER_INITIALIZE_TEMPLATE) unless File.exist?(full_path)

        content = File.read(full_path)
        if ActionCompanion.required?(content, require_line)
          say_status :skip, "#{path} already requires it", :blue
        else
          insert_into_file(path, "#{after_initialize_indent(content)}#{require_line}\n",
                           after: /config\.after_initialize do\n/)
        end
      end

      # One level deeper than the block, in the file's own step (4 spaces before 3.24.0).
      def after_initialize_indent(content)
        indent = content[/^( *)\S*config\.after_initialize do\n/, 1].to_s
        indent.empty? ? "  " : indent * 2
      end

      # Ensures config/initializers/assets.rb exists (creating it from the
      # skeleton above if absent) and that `precompile_line` is appended to
      # it — idempotently.
      def ensure_assets_precompile_line!(precompile_line)
        path = "config/initializers/assets.rb"
        full_path = File.join(destination_root, path)

        create_file(path, ASSETS_TEMPLATE) unless File.exist?(full_path)

        content = File.read(full_path)
        if precompile_line.scan(/rails_admin\S+\.(?:js|css)/).all? { |file| content.include?(file) }
          say_status :skip, "#{path} already has the precompile line", :blue
        else
          append_to_file(path, "\n#{precompile_line}\n")
        end
      end

      # Writes the RailsAdmin action's menu/title/breadcrumb locale entry (all three set to
      # `title`) under `<locale>.admin.actions.<key>` into every *.yml file already present under
      # config/locales, for every locale the file holds (Thecore::Generators::LocaleFiles). When
      # the directory has no *.yml file yet, en.yml and it.yml are created first.
      def write_action_locale_entries!(key, title)
        locales_dir = File.join(destination_root, "config", "locales")
        existing = Dir.exist?(locales_dir) ? Dir.children(locales_dir).select { |f| f.end_with?(".yml") } : []

        existing = %w[en.yml it.yml] if existing.empty?

        existing.sort.each do |file|
          rel_path = File.join("config", "locales", file)
          created = !File.exist?(File.join(destination_root, rel_path))

          create_file(rel_path, "#{File.basename(file, '.yml')}:\n") if created
          merge_action_locale_entry!(rel_path, key, title, created: created)
        end
      end

      # A file that already holds the entry for every locale stays byte-identical
      # (thecore_generators#37); a file that isn't plain YAML (aliases, dates) or holds no locale is
      # skipped with a status line (#37, #38). A rewritten file loses comments and quoting
      # (YAML.dump), and says so.
      def merge_action_locale_entry!(rel_path, key, title, created: false)
        original = File.read(File.join(destination_root, rel_path))
        data = loadable_locale_data(rel_path, original, key)
        return unless data

        missing = LocaleFiles.locales_of(data, rel_path).reject { |locale| LocaleFiles.entry?(data, locale, key) }
        return if missing.empty?

        reformatted = !created && reformatted_by_dump?(data, original)
        missing.each { |locale| add_action_entry(data, locale, key, title) }
        create_file(rel_path, YAML.dump(data), force: true, verbose: false)
        say_reformatted(rel_path) if reformatted
      end

      def reformatted_by_dump?(data, original)
        !original.strip.empty? && YAML.dump(data) != original
      end

      def say_reformatted(rel_path)
        say_status :reformatted, "#{rel_path}: rewritten as plain YAML (comments, quoting and layout are not kept)",
                   :yellow
      end

      # The file's data, or nil (with a status line) when it isn't plain YAML or holds no locale.
      def loadable_locale_data(rel_path, original, key)
        data = LocaleFiles.load(original)
        return data if LocaleFiles.locales_of(data, rel_path).any?

        say_status :skip, "#{rel_path}: no locale key#{', and its name is not a locale' if data.empty?}: add " \
                          "the entry by hand if it holds translations", :yellow
        nil
      rescue Psych::Exception => e
        say_status :skip, "#{rel_path} can't be loaded as plain YAML (#{e.class}): add " \
                          "#{File.basename(rel_path, '.yml').split('.').last}.admin.actions.#{key} by hand", :yellow
        nil
      end

      def add_action_entry(data, locale, key, title)
        data[locale] = {} unless data[locale].is_a?(Hash)
        data[locale]["admin"] = {} unless data[locale]["admin"].is_a?(Hash)
        data[locale]["admin"]["actions"] = {} unless data[locale]["admin"]["actions"].is_a?(Hash)
        data[locale]["admin"]["actions"][key] = { "menu" => title, "title" => title, "breadcrumb" => title }
      end
    end
  end
end
