class CreateReviewTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :review_tasks do |t|
      t.string :kind, null: false
      t.references :target, polymorphic: true, null: false, index: false
      t.string :trigger, null: false
      t.string :status, null: false, default: "pending"
      t.string :result
      t.jsonb :proposal
      t.string :confidence
      t.text :reason
      t.text :evidence
      t.jsonb :sources
      t.jsonb :applied_changes # changes は ActiveRecord の変更追跡のメソッドと衝突するため使えない
      t.text :error_message
      t.datetime :decided_at
      t.references :resolved_by_user, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :review_tasks, [ :status, :kind ]
    add_index :review_tasks, [ :target_type, :target_id ]
    # 同じ対象の未処理のタスクを二重に積まない
    add_index :review_tasks, [ :kind, :target_type, :target_id ], unique: true,
              where: "status IN ('pending', 'processing')", name: "index_review_tasks_on_active_target"

    add_column :artists, :classified_at, :datetime
  end
end
