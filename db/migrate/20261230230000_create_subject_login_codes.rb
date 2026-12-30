# frozen_string_literal: true

# One-time login codes of the OAuth sign-in of non-User subjects (Api::SubjectLoginCode, ADR 0008).
class CreateSubjectLoginCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :subject_login_codes do |t|
      t.string :code_digest, null: false, index: { unique: true }
      # The id Api::SubjectSession.finder takes: an app has one kind of subject.
      t.bigint :subject_id, null: false
      t.string :challenge, null: false
      t.datetime :expires_at, null: false, index: true
      t.datetime :consumed_at
      t.datetime :created_at, null: false
    end
  end
end
