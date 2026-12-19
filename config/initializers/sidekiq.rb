Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }

  config.on(:startup) do
    # ステージ（docker-compose.stg.yml）は RAILS_ENV=production で動くので、環境変数で定期ジョブを止める
    if Rails.env.production? && ENV["SIDEKIQ_CRON_DISABLED"].blank?
      Sidekiq::Cron::Job.load_from_hash(YAML.load_file(Rails.root.join("config/cron.yml")))
    end
  end

  config.death_handlers << ->(job, ex) do
    Rails.error.report(ex, handled: false, source: "sidekiq", context: { job_class: job["class"] })
  end
end

Sidekiq.configure_client do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }
end
