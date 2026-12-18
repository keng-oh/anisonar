class CreateAttributionRequestsAndDecisions < ActiveRecord::Migration[8.1]
  def change
    create_table :attribution_requests do |t|
      t.references :data_check_run, foreign_key: true
      t.references :anime_series, null: false, foreign_key: true
      t.string :status, null: false, default: "pending"
      t.text :error_message
      t.timestamps
    end
    add_index :attribution_requests, :status

    create_table :attribution_decisions do |t|
      t.references :attribution_request, null: false, foreign_key: true
      t.references :song, null: false, foreign_key: true, index: false
      t.bigint :anime_series_id, null: false
      t.bigint :from_anime_id
      t.integer :from_song_type
      t.string :result, null: false, default: "pending"
      t.jsonb :to_entries, null: false, default: []
      t.text :reason
      t.text :evidence
      t.datetime :decided_at
      t.references :created_by_user, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :attribution_decisions, [ :song_id, :anime_series_id ]
    add_index :attribution_decisions, :result

    add_column :data_check_runs, :attribution_notified_at, :datetime
  end
end
