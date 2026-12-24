source "https://rubygems.org"

# Runtime dependencies (Rails included) live only in thecore_generators.gemspec (thecore ADR 0012):
# the Dummy app (test/dummy) declares only this ATOM, so a missing one shows up as a gemspec bug.
gemspec

# Dev/test only. The suite runs on PostgreSQL, never SQLite.
gem "pg", "~> 1.1"
# Rails' test runner breaks on minitest 6.
gem "minitest", "~> 5.25"
# JUnit XML report in CI (test/support/junit_report.rb, only when JUNIT_REPORT_DIR is set).
gem "minitest-reporters", "~> 1.8"

# Test only: test/generators/thecore/action_visibility_test.rb loads the generated RailsAdmin actions, in
# their own process, with the rails_admin a new app resolves (unlocked 3.x). Not an ATOM, never required here.
gem "rails_admin", "~> 3.3", require: false

# Test only: the thecore:atom end-to-end tests autocorrect and lint the ATOMs they generate the way
# the ATOM CI line's lint job does, so they pin the versions the line pins (thecore atom-ci/v3,
# ci/versions.yml: ATOM_CI_RUBOCOP_VERSION, ATOM_CI_RUBOCOP_RAILS_VERSION). Move them together with
# the line. Never required at runtime and never part of the gemspec.
gem "rubocop", "1.93.0", require: false
gem "rubocop-rails", "2.38.0", require: false
