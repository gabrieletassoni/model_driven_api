# frozen_string_literal: true

require 'test_helper'

# MDA-142 (#37): on a fresh cluster, as in CI, parallel test workers and deploys each run
# RawSqlGrants.apply!; the first one to create the role must not make the others fail. Not
# transactional: each thread holds its own connection, a session of its own. Rails' parallel workers
# use one database each, and the role is cluster-wide, so half the sessions run in a second database.
# Another database of the cluster may already hold thecore_raw's grants, so the run uses a role name
# of its own and drops it at the end.
class RawSqlGrantsConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  ROLE = "thecore_raw_race_#{Process.pid}".freeze
  OTHER_DB = "#{ActiveRecord::Base.connection_db_config.database}_race_#{Process.pid}".freeze
  THREADS = 8

  # The second database's connection pool.
  class OtherDatabase < ActiveRecord::Base # rubocop:disable Rails/ApplicationRecord -- a pool of its own, not a model
    self.abstract_class = true
  end

  setup do
    @original_role = RawSqlGrants::ROLE
    swap_role(ROLE)
    ActiveRecord::Base.connection.execute("CREATE DATABASE #{OTHER_DB}")
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    OtherDatabase.establish_connection(config.merge(database: OTHER_DB))
  end

  teardown do
    if OtherDatabase.connected?
      OtherDatabase.connection_pool.with_connection { |conn| drop_owned(conn) }
      OtherDatabase.remove_connection
    end
    conn = ActiveRecord::Base.connection
    conn.execute("DROP DATABASE IF EXISTS #{OTHER_DB}")
    drop_owned(conn)
    conn.execute("DROP ROLE IF EXISTS #{ROLE}")
  ensure
    swap_role(@original_role)
  end

  def drop_owned(conn)
    return unless conn.select_value("SELECT 1 FROM pg_roles WHERE rolname = #{conn.quote(ROLE)}")

    conn.execute("DROP OWNED BY #{ROLE}")
  end

  def swap_role(name)
    RawSqlGrants.send(:remove_const, :ROLE)
    RawSqlGrants.const_set(:ROLE, name)
  end

  test 'MDA-142 apply! run at once by several sessions in two databases, without the role: all apply, none fails' do
    gate = Queue.new
    threads = Array.new(THREADS) do |i|
      pool = i.even? ? ActiveRecord::Base.connection_pool : OtherDatabase.connection_pool
      Thread.new do
        pool.with_connection do |conn|
          gate.pop
          RawSqlGrants.apply!(conn)
        end
      rescue StandardError => e
        e
      end
    end
    THREADS.times { gate << :go }

    results = threads.map(&:value)

    outcomes = results.map { |r| r.is_a?(Exception) ? "#{r.class}: #{r.message.lines.first}" : r }
    assert_equal [:applied] * THREADS, outcomes
    assert RawSqlGrants.protected?
    OtherDatabase.connection_pool.with_connection { |conn| assert RawSqlGrants.protected?(conn) }
  end
end
