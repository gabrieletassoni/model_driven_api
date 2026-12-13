module ModelDrivenApiApplicationRecord
    extend ActiveSupport::Concern
    
    # Fixes: https://stackoverflow.com/a/76781489
    included do
        # Every column but the API-hidden secrets (Api::HiddenSecrets, private ticket 6313): filtering or
        # sorting on a hash would reveal it a character at a time.
        def self.ransackable_attributes(auth_object = nil)
            column_names + _ransackers.keys - Api::HiddenSecrets.for(self)
        end
    
        # Only associations to ApplicationRecord models (MDA-117, #24): Ransack refuses the framework's
        # own (Action Text, Active Storage), so a filter through them was a 500.
        def self.ransackable_associations(auth_object = nil)
            reflect_on_all_associations.filter_map do |a|
                a.name.to_s if !a.polymorphic? && begin
                                                    (a.klass < ApplicationRecord)
                rescue StandardError
                                                    false
                end
            end + _ransackers.keys
        end
    end
end