# 既存のアーティストや楽曲を n8n が調べて判定し、Rails が検証して適用する見直しの 1 件。
# 種類（kind）ごとの判定の材料と適用は Reviews::Registry に並ぶクラスが持つ
class ReviewTask < ApplicationRecord
  belongs_to :target, polymorphic: true
  belongs_to :resolved_by_user, class_name: "User", optional: true

  enum :trigger, { import: "import", bulk: "bulk", scheduled: "scheduled", manual: "manual" }, prefix: true
  enum :status, { pending: "pending", processing: "processing", done: "done", failed: "failed" }
  enum :result, { applied: "applied", unchanged: "unchanged", needs_review: "needs_review", dismissed: "dismissed" }, prefix: true

  validates :kind, presence: true

  scope :active, -> { where(status: %w[pending processing]) }
  # 人の確認を待っているもの。同じ対象をあとで見直していれば、その結果のほうが正しいので、古い要確認は含めない
  scope :needs_review, -> {
    where(result: "needs_review").where(<<~SQL.squish)
      NOT EXISTS (
        SELECT 1 FROM review_tasks newer
        WHERE newer.kind = review_tasks.kind
          AND newer.target_type = review_tasks.target_type AND newer.target_id = review_tasks.target_id
          AND newer.status = 'done' AND newer.id > review_tasks.id
      )
    SQL
  }
end
