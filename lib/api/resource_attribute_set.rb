module Api
  ResourceAttributeSet = Struct.new(:attributes, :methods_list, :includes) do
    def self.for(model_class, jattrs: nil)
      jattrs ||= model_class.respond_to?(:json_attrs) ? (model_class.json_attrs || {}) : {}
      only = Array(jattrs[:only]).map(&:to_sym)
      if only.empty?
        except = Array(jattrs[:except]).map(&:to_sym)
        # What the model's default serializable_hash leaves out (Devise's sign-in tracking) stays out,
        # as in v2 (MDA-057).
        except |= Api::HiddenSecrets.left_out_by_default(model_class).map(&:to_sym)
        only = model_class.column_names.map(&:to_sym) - except
      end
      # A model's API-hidden secrets (Devise's encrypted_password, write_only_attributes such as
      # LdapServer#admin_password) are never serialized, whatever json_attrs asks (private ticket 6084, #6313).
      only -= Api::HiddenSecrets.for(model_class).map(&:to_sym)
      new(only.reject { |a| a == :id }, Array(jattrs[:methods]).map(&:to_sym), jattrs[:include])
    end

    # Parse json_attrs[:include] into { assoc_name => spec_or_nil }.
    # Handles both symbol items (:roles) and hash items (users: { only: [:id] }).
    def parsed_includes
      return {} unless includes
      Array(includes).each_with_object({}) do |item, hash|
        case item
        when Hash then item.each { |k, v| hash[k] = v }
        when Symbol then hash[item] = nil
        end
      end
    end
  end
end
