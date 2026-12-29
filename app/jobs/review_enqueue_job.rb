# 取り込み以外の経路で増えた未調査のアーティストを、毎日拾って見直しに回す（本番の定期実行）。
# 既存の全件は一括の見直しで積むので、ここでは n8n の処理が追いつく程度の件数に抑える
class ReviewEnqueueJob < ApplicationJob
  queue_as :default

  LIMIT = 200

  def perform
    kind = Reviews::ArtistClassification
    targets = Reviews::Enqueuer.unqueued(kind.bulk_targets, kind: kind::KEY)
                               .where.not(id: awaiting_human(kind))
                               .where(created_at: ..1.day.ago).order(:created_at).limit(LIMIT).to_a
    count = Reviews::Enqueuer.call(kind: kind::KEY, targets:, trigger: :scheduled)
    Rails.logger.info "[ReviewEnqueueJob] enqueued #{count} #{kind::KEY} tasks"
  end

  private

    # 要確認のものは、同じ資料で見直しても結果が変わりにくい。人が処理するまで積まず、枠を未調査のものに回す
    def awaiting_human(kind)
      ReviewTask.needs_review.where(kind: kind::KEY, target_type: kind.bulk_targets.klass.polymorphic_name).select(:target_id)
    end
end
