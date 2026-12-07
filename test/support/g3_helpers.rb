# Helpers for the lib/ and initializers/ tests converted from RSpec (stub_const, logger spies).
module G3Helpers
  # Defines parent::name as value for the block, then restores what was there before (stub_const).
  def with_const(parent, name, value)
    had = parent.const_defined?(name, false)
    previous = parent.const_get(name, false) if had
    parent.send(:remove_const, name) if had
    parent.const_set(name, value)
    yield
  ensure
    parent.send(:remove_const, name) if parent.const_defined?(name, false)
    parent.const_set(name, previous) if had
  end

  # Defines Endpoints::<name> as klass until the returned lambda is called (stub_const for a
  # setup/teardown pair); creates the Endpoints namespace too when the Dummy app has none.
  def stub_endpoint(name, klass)
    created = !Object.const_defined?(:Endpoints, false)
    Object.const_set(:Endpoints, Module.new) if created
    previous = Endpoints.const_get(name, false) if Endpoints.const_defined?(name, false)
    replace_endpoint(name, klass)
    lambda do
      replace_endpoint(name, previous)
      Object.send(:remove_const, :Endpoints) if created
    end
  end

  # Endpoints::<name> becomes klass (nil: removed).
  def replace_endpoint(name, klass)
    Endpoints.send(:remove_const, name) if Endpoints.const_defined?(name, false)
    Endpoints.const_set(name, klass) if klass
  end

  # Runs the block with Rails.logger.warn swallowed and returns the messages it received
  # (nil for a call that passed only a block).
  def capture_warns(&block)
    warns = []
    Rails.logger.stub(:warn, ->(message = nil, &_blk) { warns << message }, &block)
    warns
  end
end
