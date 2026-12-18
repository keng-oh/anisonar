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
  scope :needs_review, -> { where(result: "needs_review") }
end
