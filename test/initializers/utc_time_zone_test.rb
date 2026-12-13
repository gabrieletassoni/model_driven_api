require "test_helper"

# Covers the UTC-only contract that replaced the old global
# TimeWithZone#as_json -> utc monkeypatch (config/initializers/time_with_zone.rb):
# the app zone is enforced at boot instead, and a value deliberately localized with
# in_time_zone keeps its own offset in JSON.
class UtcTimeZoneTest < ActiveSupport::TestCase
  test "MDA-130 ModelDrivenApi.enforce_utc! accepts UTC, with or without an explicit :utc ActiveRecord storage" do
    assert_nothing_raised { ModelDrivenApi.enforce_utc!("UTC") }
    assert_nothing_raised { ModelDrivenApi.enforce_utc!("Etc/UTC", :utc) }
  end

  test "MDA-130 ModelDrivenApi.enforce_utc! refuses a non-UTC config.time_zone" do
    error = assert_raises(ArgumentError) { ModelDrivenApi.enforce_utc!("Europe/Rome") }
    assert_match(/config\.time_zone/, error.message)
  end

  test "MDA-130 ModelDrivenApi.enforce_utc! refuses local ActiveRecord storage" do
    error = assert_raises(ArgumentError) { ModelDrivenApi.enforce_utc!("UTC", :local) }
    assert_match(/default_timezone/, error.message)
  end

  test "MDA-130 boots the dummy app in UTC" do
    assert_equal "UTC", Time.zone.name
  end

  # JSON rendering of TimeWithZone

  def instant = Time.utc(2026, 8, 29, 8, 0, 0)

  test "MDA-131 JSON rendering of TimeWithZone renders a plain (UTC) value as ...Z, as before" do
    assert_equal '"2026-08-29T08:00:00.000Z"', instant.in_time_zone.to_json
  end

  test "MDA-131 JSON rendering of TimeWithZone keeps the offset of a value deliberately localized to another zone" do
    assert_equal '"2026-08-29T10:00:00.000+02:00"', instant.in_time_zone("Europe/Rome").to_json
  end
end
