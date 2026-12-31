class CoverImageBulkResolveJob < ApplicationJob
  queue_as :default
  sidekiq_options retry: 3

  BATCH_SIZE = 50

  def perform
    count = CoverImages::BulkEnqueuer.call(limit: BATCH_SIZE)
    Rails.logger.info "[CoverImageBulkResolveJob] enqueued #{count} CoverImageResolveJob(s)."
  end
end
