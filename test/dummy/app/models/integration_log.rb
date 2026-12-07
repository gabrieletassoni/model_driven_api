# Host contract (thecore ADR 0014 kind C, docs/BEHAVIOUR_INVENTORY.md): the host's IntegrationLog
# model, which SafeSqlExecutor writes to only when the host defines it. Minimal stub of its shape:
# `create!(severity:, description:, data:)`. The entries stay in memory for the tests to read.
class IntegrationLog
  def self.entries = (@entries ||= [])

  def self.create!(severity:, description:, data:)
    entries << {severity: severity, description: description, data: data}
  end
end
