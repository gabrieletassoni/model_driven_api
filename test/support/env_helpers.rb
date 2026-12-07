# Runs the block with the given ENV values (nil deletes the key), restoring the previous ones after.
module EnvHelpers
  def with_env(values)
    saved = values.keys.index_with { |key| ENV[key] }
    values.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end
end
