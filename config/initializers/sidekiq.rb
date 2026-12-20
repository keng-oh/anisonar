Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }

  config.on(:startup) do
    # 本番だけ。ステージ（RAILS_ENV=staging）で Spotify の照合や DB のダンプが本番と同じ間隔で動くのを防ぐ
    if Rails.env.production?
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
