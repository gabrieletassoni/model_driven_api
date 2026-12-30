require "test_helper"
require "rake"

# rake thecore:db:raw_grants (host ADR 0048, private ticket 6093): rebuilds the thecore_raw role's privileges
# at every deploy. Transactional: the role, the grants and the DDL below are rolled back.
class RawSqlGrantsTest < ActiveSupport::TestCase
  include G3Helpers

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("thecore:db:raw_grants")
  end

  def conn = ActiveRecord::Base.connection

  def raw_grants
    task = Rake::Task["thecore:db:raw_grants"]
    task.reenable
    task.invoke
  end

  def readable?(table, column)
    conn.select_value("SELECT has_column_privilege('thecore_raw', #{conn.quote(table)}, #{conn.quote(column)}, 'SELECT')")
  end

  test "MDA-093 leaves no column whose name looks like a secret readable by thecore_raw" do
    raw_grants

    columns = conn.select_rows(<<~SQL)
      SELECT c.relname, a.attname
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      JOIN pg_attribute a ON a.attrelid = c.oid
      WHERE n.nspname = current_schema() AND c.relkind IN ('r', 'p', 'v', 'm', 'f') AND a.attnum > 0 AND NOT a.attisdropped
    SQL
    secrets = columns.select { |_, column| column.match?(/passw|secret|token|_key|crypt|salt|certificate|otp|ssn|cvv|cvc/i) }

    assert_includes secrets, ["users", "encrypted_password"]
    assert_includes secrets, ["ldap_servers", "admin_password"]
    assert_equal [], secrets.select { |table, column| readable?(table, column) }
  end

  test "MDA-093 denies every column of the excluded tables" do
    raw_grants

    %w[ldap_servers thecore_settings used_tokens push_subscribers subject_login_codes].each do |table|
      assert_equal false, readable?(table, "id"), "#{table}.id is readable"
    end
  end

  test "MDA-093 puts back the role's attributes when someone changed them" do
    raw_grants
    conn.execute("ALTER ROLE thecore_raw LOGIN INHERIT CREATEDB")

    raw_grants

    attributes = conn.select_rows(<<~SQL).first
      SELECT rolcanlogin, rolinherit, rolsuper, rolcreatedb, rolcreaterole, rolreplication, rolbypassrls
      FROM pg_roles WHERE rolname = 'thecore_raw'
    SQL
    assert_equal [false] * 7, attributes
  end

  test "MDA-093 makes a new non-secret column on users readable, and a new secret one not, at the next run" do
    raw_grants
    conn.execute("ALTER TABLE users ADD COLUMN nickname varchar, ADD COLUMN api_key varchar")
    assert_equal false, readable?("users", "nickname")

    raw_grants

    assert_equal true, readable?("users", "nickname")
    assert_equal true, readable?("users", "email")
    assert_equal false, readable?("users", "api_key")
  end

  test "MDA-093 keeps a table created after the run readable" do
    raw_grants
    conn.execute("CREATE TABLE raw_grants_new_things (id bigint, name varchar)")

    assert_equal true, readable?("raw_grants_new_things", "name")
  end

  # A view reads with its owner's privileges (the superuser app): an alias would hide the secret
  # from the column-name check, so only a security_invoker view, which reads as thecore_raw, is open.
  test "MDA-093 denies views and materialized views that read as their owner, and opens security_invoker views" do
    conn.execute("CREATE VIEW raw_grants_hashes AS SELECT id, encrypted_password AS digest FROM users")
    conn.execute("CREATE MATERIALIZED VIEW raw_grants_settings AS SELECT id FROM thecore_settings")
    conn.execute("CREATE VIEW raw_grants_emails WITH (security_invoker = true) AS SELECT id, email FROM users")

    raw_grants

    assert_equal false, readable?("raw_grants_hashes", "id")
    assert_equal false, readable?("raw_grants_settings", "id")
    assert_equal true, readable?("raw_grants_emails", "email")
  end

  test "MDA-093 takes set_config away from thecore_raw" do
    raw_grants

    assert_equal false, conn.select_value("SELECT has_function_privilege('thecore_raw', 'pg_catalog.set_config(text, text, boolean)', 'EXECUTE')")
    assert_equal [], RawSqlGrants.reasons
  end

  test "MDA-093 is idempotent" do
    raw_grants
    assert_nothing_raised { raw_grants }
    assert_equal true, RawSqlGrants.protected?
  end

  test "MDA-093 when the database user is not superuser: does not fail, warns, and leaves the protection reported as reduced" do
    conn.execute("CREATE ROLE raw_grants_app NOLOGIN NOSUPERUSER")
    conn.execute("SET LOCAL SESSION AUTHORIZATION raw_grants_app")

    warns = capture_warns do
      assert_nothing_raised { raw_grants }
    end

    assert warns.any? { |message| message.to_s.match?(/not superuser/) }, "expected a 'not superuser' warning, got #{warns.inspect}"
    assert_equal false, RawSqlGrants.protected?
    reasons = RawSqlGrants.reasons
    assert reasons.include?("role_not_usable") || reasons == ["role_missing"], "unexpected reasons #{reasons.inspect}"
  end

  test "MDA-095 RawSqlGrants.report_at_boot warns with the reasons when the protection is reduced" do
    warns = capture_warns do
      raw_grants
      conn.execute("GRANT EXECUTE ON FUNCTION pg_catalog.set_config(text, text, boolean) TO PUBLIC")

      RawSqlGrants.report_at_boot
    end

    assert warns.any? { |message| message.to_s.match?(/reduced protection.*set_config_executable/) }, "got #{warns.inspect}"
  end

  test "MDA-095 RawSqlGrants.report_at_boot says nothing when the protection is full" do
    warns = capture_warns do
      raw_grants

      RawSqlGrants.report_at_boot
    end

    assert_empty warns
  end

  test "MDA-095 RawSqlGrants.report_at_boot never stops the boot when the database cannot be asked" do
    warns = capture_warns do
      RawSqlGrants.stub(:reasons, proc { raise ActiveRecord::ConnectionNotEstablished }) do
        assert_nothing_raised { RawSqlGrants.report_at_boot }
      end
    end

    assert warns.any? { |message| message.to_s.match?(/could not be checked/) }, "got #{warns.inspect}"
  end

  test "MDA-094 runs at the end of thecore:db:seed, which thecore:db:update and the image entrypoint run" do
    applied = false
    apply = proc do
      applied = true
      :applied
    end
    Rails::Engine.stub(:subclasses, []) do
      Rake::Task["db:seed"].stub(:invoke, proc { refute applied, "apply! ran before db:seed" }) do
        RawSqlGrants.stub(:apply!, apply) do
          seed = Rake::Task["thecore:db:seed"]
          seed.reenable
          seed.invoke
        end
      end
    end

    assert applied, "RawSqlGrants.apply! was not called"
  end
end
