# 帰属の付け替えの依頼。シリーズごとに 1 件作り、n8n が Wikipedia を資料に LLM で曲ごとに判断して返す
class AttributionRequest < ApplicationRecord
  belongs_to :anime_series
  belongs_to :data_check_run, optional: true
  has_many :decisions, class_name: "AttributionDecision", dependent: :destroy

  enum :status, { pending: "pending", processing: "processing", done: "done", failed: "failed" }

  scope :unfinished, -> { where(status: %w[pending processing]) }
end
