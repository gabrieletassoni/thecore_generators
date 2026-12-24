# frozen_string_literal: true

require 'test_helper'
require 'generators/thecore/app_template_settings'

# The App template's switches, read before it writes anything (GEN-069).
class AppTemplateSettingsTest < ActiveSupport::TestCase
  Settings = Thecore::Generators::AppTemplateSettings
  NON_INTERACTIVE = { 'THECORE_APP_TEMPLATE_NON_INTERACTIVE' => '1' }.freeze

  def error_message(&)
    assert_raises(Settings::Error, &).message
  end

  test 'GEN-069 interactively an unset switch is asked: run_installers, forge and licence are nil' do
    assert_nil Settings.run_installers({})
    assert_nil Settings.forge({})
    assert_nil Settings.licence({})
    assert_nil Settings.licence('THECORE_APP_TEMPLATE_LICENCE' => ' ')
    assert_nil Settings.run_installers('THECORE_APP_TEMPLATE_NON_INTERACTIVE' => ' ')
  end

  test 'GEN-069 RUN_INSTALLERS is true or false in any case, required non-interactively' do
    { 'true' => true, ' TRUE ' => true, 'False' => false }.each do |raw, value|
      assert_equal value, Settings.run_installers(NON_INTERACTIVE.merge('THECORE_APP_TEMPLATE_RUN_INSTALLERS' => raw))
    end
    assert_match(/\ATHECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_RUN_INSTALLERS is not -- /,
                 error_message { Settings.run_installers(NON_INTERACTIVE) })
    assert_equal('THECORE_APP_TEMPLATE_RUN_INSTALLERS must be "true" or "false", got "please".',
                 error_message do
                   Settings.run_installers(NON_INTERACTIVE.merge('THECORE_APP_TEMPLATE_RUN_INSTALLERS' => 'please'))
                 end)
  end

  test 'GEN-069 FORGE is github or gitlab, required non-interactively' do
    assert_equal 'gitlab', Settings.forge('THECORE_APP_TEMPLATE_FORGE' => ' GitLab ')
    assert_equal 'github', Settings.forge(NON_INTERACTIVE.merge('THECORE_APP_TEMPLATE_FORGE' => 'github'))
    assert_equal('THECORE_APP_TEMPLATE_FORGE must be one of github, gitlab, got "bitbucket".',
                 error_message { Settings.forge('THECORE_APP_TEMPLATE_FORGE' => 'bitbucket') })
    assert_equal('THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_FORGE is not -- set it to ' \
                 '"github" or "gitlab" to say which forge\'s CI the app gets.',
                 error_message { Settings.forge(NON_INTERACTIVE) })
  end

  test 'GEN-069 LICENCE is an SPDX id or expression or proprietary, required non-interactively' do
    assert_equal 'MIT', Settings.licence(NON_INTERACTIVE.merge('THECORE_APP_TEMPLATE_LICENCE' => ' mit '))
    assert_equal 'LicenseRef-Bancolini-Proprietary', Settings.licence('THECORE_APP_TEMPLATE_LICENCE' => 'Proprietary')
    assert_equal 'Apache-2.0 OR MIT', Settings.licence('THECORE_APP_TEMPLATE_LICENCE' => 'Apache-2.0 OR MIT')
    assert_equal 'LicenseRef-Acme-Proprietary',
                 Settings.licence('THECORE_APP_TEMPLATE_LICENCE' => 'LicenseRef-Acme-Proprietary')
    assert_equal('THECORE_APP_TEMPLATE_LICENCE must be an SPDX licence id or expression, or "proprietary", ' \
                 'got "MIT; rm -rf".',
                 error_message { Settings.licence('THECORE_APP_TEMPLATE_LICENCE' => 'MIT; rm -rf') })
    assert_equal('THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_LICENCE is not -- set it to ' \
                 'the SPDX id of the app\'s licence (e.g. "MIT" for a public app) or to "proprietary".',
                 error_message { Settings.licence(NON_INTERACTIVE) })
  end
end
