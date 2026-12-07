source "https://rubygems.org"

# Runtime dependencies (Rails included) live only in model_driven_api.gemspec (thecore ADR 0012):
# the Dummy app (test/dummy) declares only this ATOM, so a missing one shows up as a gemspec bug.
gemspec

# Dev/test only. The suite runs on PostgreSQL, never SQLite, and never on a real Redis.
gem "pg", "~> 1.1"
# Rails' test runner breaks on minitest 6.
gem "minitest", "~> 5.25"
# JUnit XML report in CI (test/support/junit_report.rb, only when JUNIT_REPORT_DIR is set).
gem "minitest-reporters", "~> 1.8"
