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

  # Runs the block with Rails.logger.warn swallowed and returns the messages it received
  # (nil for a call that passed only a block).
  def capture_warns(&block)
    warns = []
    Rails.logger.stub(:warn, ->(message = nil, &_blk) { warns << message }, &block)
    warns
  end
end
