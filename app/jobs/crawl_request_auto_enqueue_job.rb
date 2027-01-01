# 処理待ちのクロール依頼が少なくなったら補充する（n8n が順に処理する）。
# 半分までは、新シーズンの曲をまだ集めていないクロール済みのシリーズを戻し、
# 残りは未依頼のアニメを、最近の作品と人気の作品から半分ずつ選ぶ。
class CrawlRequestAutoEnqueueJob < ApplicationJob
  queue_as :default

  LOW_WATER = 5
  BATCH_SIZE = 10

  def perform
    pending = CrawlRequest.pending.count
    return if pending >= LOW_WATER

    renewed = CrawlRequests::NewSeasonRetryService.call(limit: BATCH_SIZE / 2)
    limit = BATCH_SIZE - renewed.size
    recent = CrawlRequests::BulkEnqueueService.call(limit: limit / 2, strategy: :recent)
    popular = CrawlRequests::BulkEnqueueService.call(limit: limit - recent.size, strategy: :popular)
    Rails.logger.info "[CrawlRequestAutoEnqueueJob] pending=#{pending} renewed=#{renewed.size} enqueued recent=#{recent.size} popular=#{popular.size}"
  end
end
