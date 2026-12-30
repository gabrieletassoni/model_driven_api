require "test_helper"

# POST /api/v2|v3/raw/sql runs a query sent by any authenticated user (host ADR 0048, private ticket 5835):
# one plain SELECT, in a READ ONLY transaction with limits, always rolled back, never with
# PostgreSQL's error message in the answer. Not transactional: the executor opens its own
# top-level transaction, exactly as in production.
class ApiRawSqlTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  setup do
    @user = create_user
    # As every deploy leaves it (thecore:db:raw_grants, private ticket 6093).
    RawSqlGrants.apply!
  end

  teardown do
    conn.execute("SELECT pg_advisory_unlock_all()")
    conn.execute("DELETE FROM roles WHERE name LIKE 'raw-sql-%'")
    conn.execute("DROP TABLE IF EXISTS raw_sql_copy")
    @user.destroy
  end

  def conn = ActiveRecord::Base.connection

  def raw_sql(version, query)
    post "/api/#{version}/raw/sql", params: {query: query}.to_json,
      headers: auth_headers_for(@user).merge("Content-Type" => "application/json")
  end

  def body = JSON.parse(response.body)

  def create_roles(*names)
    names.each { |name| conn.execute("INSERT INTO roles (name, created_at, updated_at) VALUES (#{conn.quote(name)}, now(), now())") }
  end

  def role_names = conn.select_values("SELECT name FROM roles WHERE name LIKE 'raw-sql-%' ORDER BY name")

  # a statement that writes or keeps state
  {
    "several statements" => ["SELECT 1 AS result; INSERT INTO roles (name, created_at, updated_at) VALUES ('raw-sql-multi', now(), now())", "only_single_select"],
    "a data-modifying CTE" => ["WITH x AS (INSERT INTO roles (name, created_at, updated_at) VALUES ('raw-sql-cte', now(), now()) RETURNING id) SELECT json_agg(x) AS result FROM x", "data_modifying_statement"],
    "a CTE with UPDATE" => ["WITH x AS (UPDATE roles SET name = 'raw-sql-renamed' RETURNING id) SELECT json_agg(x) AS result FROM x", "data_modifying_statement"],
    "SELECT INTO" => ["SELECT name INTO raw_sql_copy FROM roles", "data_modifying_statement"],
    "FOR UPDATE" => ["SELECT json_agg(id) AS result FROM roles FOR UPDATE", "locking_clause"],
    "lo_create" => ["SELECT lo_create(0) AS result", "function_not_allowed"],
    "a session advisory lock" => ["SELECT pg_advisory_lock(4242) AS result", "function_not_allowed"],
    "set_config('role')" => ["SELECT set_config('role', 'none', true) AS result", "function_not_allowed"],
    "set_config('session_authorization')" => ["SELECT set_config('session_authorization', 'postgres', true) AS result", "function_not_allowed"],
    "a schema-qualified denied function" => ["SELECT pg_catalog.pg_terminate_backend(1) AS result", "function_not_allowed"],
    "EXPLAIN" => ["EXPLAIN SELECT 1", "only_single_select"],
    "a syntax error" => ["SELEC 1", "syntax_error"]
  }.each do |label, (query, reason)|
    test "MDA-085 a statement that writes or keeps state: rejects #{label} with 422 in v3 and 400 in v2, and writes nothing" do
      raw_sql("v3", query)
      assert_response 422
      assert_equal({"error" => "raw_sql_rejected", "reason" => reason}, body)

      raw_sql("v2", query)
      assert_response 400
      assert_equal({"error" => "raw_sql_rejected", "reason" => reason}, body)

      assert_empty role_names
      assert_equal false, conn.table_exists?("raw_sql_copy")
    end
  end

  # a proper SELECT
  PROPER_SELECT = "SELECT json_agg(name ORDER BY name) AS result FROM roles WHERE name LIKE 'raw-sql-%'".freeze

  test "MDA-083 a proper SELECT answers in v2 with the value of result, as before" do
    create_roles("raw-sql-a", "raw-sql-b")
    raw_sql("v2", PROPER_SELECT)

    assert_response 200
    assert_equal '["raw-sql-a", "raw-sql-b"]', response.body
  end

  test "MDA-084 a proper SELECT answers in v3 with the rows as a plain array, as before" do
    create_roles("raw-sql-a", "raw-sql-b")
    raw_sql("v3", PROPER_SELECT)

    assert_response 200
    assert_equal [{"result" => '["raw-sql-a", "raw-sql-b"]'}], body
  end

  # query_to_xml runs SQL hidden in a string, out of the parser's sight (ADR 0048).
  HIDDEN_LOCK = "SELECT query_to_xml('SELECT pg_advisory_lock(4242)', true, false, '') AS result".freeze

  def advisory_locks = conn.select_value("SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND objid = 4242")

  test "MDA-087 a session advisory lock taken out of the parser's sight is not permitted to the thecore_raw role" do
    raw_sql("v3", HIDDEN_LOCK)

    assert_response 422
    assert_equal({"error" => "raw_sql_rejected", "reason" => "not_permitted"}, body)
    assert_equal 0, advisory_locks
  end

  # Where the app is not superuser the grants are skipped: the lock must still not outlive the
  # request on the pooled connection.
  test "MDA-087 a session advisory lock taken out of the parser's sight does not outlive the request on an installation without the role" do
    RawSqlGrants.stub(:protected?, false) do
      with_env("RAW_SQL_ALLOW_REDUCED" => "true") { raw_sql("v3", HIDDEN_LOCK) }
    end

    assert_response 200
    assert_equal 0, advisory_locks
  end

  test "MDA-087 runs the query READ ONLY, so a write the parser cannot see is not permitted" do
    raw_sql("v3", "SELECT nextval('roles_id_seq') AS result")

    assert_response 422
    assert_equal({"error" => "raw_sql_rejected", "reason" => "not_permitted"}, body)
  end

  test "MDA-086 stops a query over RAW_SQL_STATEMENT_TIMEOUT" do
    query = "SELECT count(*) AS result FROM generate_series(1, 1000000000)"
    with_env("RAW_SQL_STATEMENT_TIMEOUT" => "100ms") do
      raw_sql("v3", query)
      assert_response 422
      assert_equal({"error" => "raw_sql_failed", "reason" => "timeout"}, body)

      raw_sql("v2", query)
      assert_response 400
      assert_equal({"error" => "raw_sql_failed", "reason" => "timeout"}, body)
    end
  end

  test "MDA-086 answers 413 in v3 (400 in v2) for a result over RAW_SQL_MAX_RESULT_BYTES" do
    query = "SELECT repeat('x', 100) AS result"
    with_env("RAW_SQL_MAX_RESULT_BYTES" => "50") do
      raw_sql("v3", query)
      assert_response 413
      assert_equal({"error" => "raw_sql_failed", "reason" => "result_too_large"}, body)

      raw_sql("v2", query)
      assert_response 400
      assert_equal({"error" => "raw_sql_failed", "reason" => "result_too_large"}, body)
    end
  end

  test "MDA-085 rejects a query over RAW_SQL_MAX_QUERY_BYTES before parsing it" do
    with_env("RAW_SQL_MAX_QUERY_BYTES" => "20") do
      raw_sql("v3", "SELECT 1 AS result, 2 AS other, 3 AS third")
    end

    assert_response 422
    assert_equal({"error" => "raw_sql_rejected", "reason" => "query_too_large"}, body)
  end

  test "MDA-092 ignores a byte cap that is not a number instead of failing every query" do
    with_env("RAW_SQL_MAX_QUERY_BYTES" => "10MB") do
      raw_sql("v3", "SELECT 1 AS result")
    end

    assert_response 200
    assert_equal [{"result" => 1}], body
  end

  test "MDA-086 never answers with PostgreSQL's message, only the SQLSTATE" do
    raw_sql("v3", "SELECT secret_column AS result FROM roles")

    assert_response 422
    assert_equal({"error" => "raw_sql_failed", "reason" => "query_error", "sqlstate" => "42703"}, body)
    refute_includes response.body, "secret_column"
  end

  # with RAW_SQL_ENFORCE=false. IntegrationLog is a host contract (thecore ADR 0014 kind C): the
  # Dummy app's stub (test/dummy/app/models/integration_log.rb) stands for a host that defines it.

  def logs = IntegrationLog.entries

  def setup_enforce_false
    create_roles("raw-sql-a")
    IntegrationLog.entries.clear
  end

  test "MDA-091 with RAW_SQL_ENFORCE=false logs a rejected query as an IntegrationLog warning and runs it the old way (host contract: IntegrationLog present)" do
    setup_enforce_false
    with_env("RAW_SQL_ENFORCE" => "false") do
      raw_sql("v3", "SELECT 1 AS x; SELECT name AS result FROM roles WHERE name = 'raw-sql-a'")
    end

    assert_response 200
    assert_equal [{"result" => "raw-sql-a"}], body
    assert_equal 1, logs.size
    assert_equal "warning", logs.first[:severity]
    assert_equal "only_single_select", logs.first[:data][:reason]
  end

  test "MDA-091 with RAW_SQL_ENFORCE=false falls back without logging and without raising when the host has no IntegrationLog (host contract: IntegrationLog absent)" do
    setup_enforce_false
    integration_log = ::IntegrationLog # loads it, so it can be put back
    Object.send(:remove_const, :IntegrationLog)
    with_env("RAW_SQL_ENFORCE" => "false") do
      refute defined?(::IntegrationLog), "IntegrationLog must be absent while the request runs"
      raw_sql("v3", "SELECT 1 AS x; SELECT name AS result FROM roles WHERE name = 'raw-sql-a'")
      refute defined?(::IntegrationLog), "IntegrationLog must be absent while the request runs"
    end

    assert_response 200
    assert_equal [{"result" => "raw-sql-a"}], body
    assert_empty integration_log.entries
  ensure
    Object.const_set(:IntegrationLog, integration_log) if integration_log && !Object.const_defined?(:IntegrationLog, false)
  end

  test "MDA-090 with RAW_SQL_ENFORCE=false falls back the old way in v2 too, answering with the value of result" do
    setup_enforce_false
    with_env("RAW_SQL_ENFORCE" => "false") do
      raw_sql("v2", "SELECT 1 AS x; SELECT to_json(name) AS result FROM roles WHERE name = 'raw-sql-a'")
    end

    assert_response 200
    assert_equal '"raw-sql-a"', response.body
    assert_equal 1, logs.size
  end

  test "MDA-090 with RAW_SQL_ENFORCE=false does not rerun a query that timed out" do
    setup_enforce_false
    with_env("RAW_SQL_ENFORCE" => "false", "RAW_SQL_STATEMENT_TIMEOUT" => "100ms") do
      raw_sql("v3", "SELECT count(*) AS result FROM generate_series(1, 1000000000)")
    end

    assert_response 422
    assert_equal({"error" => "raw_sql_failed", "reason" => "timeout"}, body)
    assert_empty logs
  end

  test "MDA-090 with RAW_SQL_ENFORCE=false does not rerun a query that is simply broken" do
    setup_enforce_false
    with_env("RAW_SQL_ENFORCE" => "false") do
      raw_sql("v3", "SELECT secret_column AS result FROM roles")
    end

    assert_response 422
    assert_empty logs
  end

  test "MDA-089 under reduced protection every query is refused, unless RAW_SQL_ALLOW_REDUCED=true" do
    RawSqlGrants.stub(:protected?, false) do
      %w[v3 v2].each do |version|
        raw_sql(version, "SELECT 1 AS result")
        assert_equal({"error" => "raw_sql_rejected", "reason" => "protection_reduced"}, body)
      end
      assert_response 400
      with_env("RAW_SQL_ENFORCE" => "false") { raw_sql("v3", "SELECT 1 AS result") }
      assert_response 422
      with_env("RAW_SQL_ALLOW_REDUCED" => " TRUE ") { raw_sql("v3", "SELECT 1 AS result") }
      assert_response 200
      assert_equal [{"result" => 1}], body
    end
  end

  test "MDA-090 with RAW_SQL_ENFORCE=false a not_permitted query is never rerun" do
    setup_enforce_false
    with_env("RAW_SQL_ENFORCE" => "false") do
      raw_sql("v3", "SELECT json_agg(encrypted_password) AS result FROM users")
    end

    assert_response 422
    assert_equal({"error" => "raw_sql_rejected", "reason" => "not_permitted"}, body)
    assert_empty logs
  end

  test "MDA-090 the RAW_SQL_ENFORCE=false rerun takes only SELECT statements: none can leave the role or the transaction" do
    setup_enforce_false
    escape = "RESET ROLE; DELETE FROM roles WHERE name = 'raw-sql-a'; COMMIT"
    with_env("RAW_SQL_ENFORCE" => "false") do
      [
        "SELECT 1; #{escape}; SELECT 1 AS result",
        "SELECT 1; COMMIT; SELECT 1 AS result",
        "SELECT 1; SET ROLE NONE; SELECT 1 AS result",
        "SELECT 1; ROLLBACK"
      ].each do |query|
        raw_sql("v3", query)

        assert_response 422, query
        assert_equal({"error" => "raw_sql_rejected", "reason" => "only_single_select"}, body, query)
      end
    end

    assert Role.exists?(name: "raw-sql-a")
  end

  test "MDA-090 the RAW_SQL_ENFORCE=false rerun runs as thecore_raw and answers the enforced body" do
    setup_enforce_false
    with_env("RAW_SQL_ENFORCE" => "false") do
      raw_sql("v3", "SELECT current_user AS who FOR UPDATE")
      assert_response 200
      assert_equal [{"who" => "thecore_raw"}], body

      raw_sql("v3", "SELECT 1/0 AS x FOR UPDATE")
      assert_response 422
      assert_equal({"error" => "raw_sql_failed", "reason" => "query_error", "sqlstate" => "22012"}, body)

      raw_sql("v3", "SELECT 1 AS x; SELECT encrypted_password AS y FROM users")
      assert_response 422
      assert_equal({"error" => "raw_sql_rejected", "reason" => "not_permitted"}, body)
    end
  end

  test "MDA-082 any authenticated user; GET with ?query= is the same as POST; no token 401" do
    get "/api/v3/raw/sql", params: {query: "SELECT 7 AS x"}, headers: auth_headers_for(@user).except("Content-Type")
    assert_response 200
    assert_equal [{"x" => 7}], body

    post "/api/v3/raw/sql", params: {query: "SELECT 7 AS x"}.to_json, headers: {"Content-Type" => "application/json"}
    assert_response 401
  end
end
