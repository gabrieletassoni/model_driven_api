module Api
  # The API-hidden secrets of a model (private ticket 6313, ADR 0006): its columns named like a secret
  # (Rails' filter_parameters convention) that the model already hides in some way: left out of its
  # default serializable_hash (Devise's encrypted_password), listed in its own json_attrs[:except]
  # (thecore_example_overrides' encrypted_access_token), or declared in write_only_attributes. They are
  # never readable through the API: not in v3 attributes, not in v2 answers, not through v2 request
  # options, not through Ransack filters or sorts. Since 3.25.0 every column named like a secret is
  # hidden too, unless the model lists it in api_readable_secrets.
  module HiddenSecrets
    # Names Rails treats as secrets, on top of the host's own filter_parameters.
    SECRET_NAMES = %i[passw secret token _key crypt salt certificate otp ssn cvv cvc].freeze

    module_function

    # Column names (Strings), memoized per class.
    def for(klass)
      return [] unless klass.is_a?(Class) && klass < ActiveRecord::Base && !klass.abstract_class?

      (@hidden ||= Concurrent::Map.new).compute_if_absent(klass) do
        hidden_columns = left_out_by_default(klass) | excepted_by_json_attrs(klass)
        # Default-deny by name (MDA-116, #24): every column named like a secret, unless the model
        # declares it readable (self.api_readable_secrets); plus what the model hides and the host's
        # filter_parameters name; write_only_attributes are secrets by declaration, whatever their name.
        by_name = klass.column_names.grep(SECRET_PATTERN)
        hidden_by_name = hidden_columns.select { |column| secret_name?(column) }
        secrets = (by_name | hidden_by_name) - declared(klass, :api_readable_secrets)
        (secrets | declared(klass, :write_only_attributes)).freeze
      end
    end

    # The names a model lists in its class method +name+ (write_only_attributes, api_readable_secrets).
    def declared(klass, name)
      klass.respond_to?(name) ? Array(klass.public_send(name)).map(&:to_s) : []
    end

    # The secret names alone, without the host's filter_parameters (which may list email): the same
    # rule as the thecore_raw grants' SECRET_COLUMN.
    SECRET_PATTERN = Regexp.union(SECRET_NAMES.map(&:to_s))

    def secret_name?(name)
      @secret_filter ||= ActiveSupport::ParameterFilter.new(SECRET_NAMES + Rails.application.config.filter_parameters)
      @secret_filter.filter(name.to_s => "x")[name.to_s] != "x"
    end

    def left_out_by_default(klass)
      klass.column_names - klass.new.serializable_hash.keys
    rescue => e
      Rails.logger.warn("[model_driven_api] HiddenSecrets: #{klass.name}.new failed (#{e.class}), " \
                        "secrets hidden by its serializable_hash are not detected")
      []
    end

    def excepted_by_json_attrs(klass)
      attrs = klass.respond_to?(:json_attrs) ? klass.json_attrs : nil
      attrs.is_a?(Hash) ? Array(attrs[:except] || attrs["except"]).map(&:to_s) : []
    end
  end
end
