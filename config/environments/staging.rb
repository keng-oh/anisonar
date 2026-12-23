# ステージ（docker-compose.stg.yml）。本番と同じ設定で動かし、違いはここに集める
require_relative "production"

Rails.application.configure do
  # アクセス解析は本番だけ（production.rb の設定を打ち消す）
  config.x.cloudflare_web_analytics_token = nil

  # メールは本番の宛先に送らず、ステージの MailHog に送って Web UI で確かめる
  config.action_mailer.delivery_method = :smtp
  config.action_mailer.smtp_settings = { address: ENV.fetch("SMTP_ADDRESS", "mailhog"), port: ENV.fetch("SMTP_PORT", "1025").to_i }
end
