class RobotsController < ApplicationController
  # 本番だけ検索エンジンに巡回させる。ステージなどは全面禁止にして、検索結果に出ないようにする
  def show
    expires_in 1.hour, public: true
    render plain: Rails.env.production? ? production_body : "User-agent: *\nDisallow: /\n"
  end

  private

  # 2 つ目のグループは AI の学習用クローラー。学習に使われるのをトップページだけにする。
  # AI 検索用（OAI-SearchBot など）は訪問につながりうるので、名指しせず通常のクローラーと同じに扱う
  def production_body
    <<~TXT
      User-agent: *
      Disallow: /admin
      Disallow: /sidekiq
      Disallow: /api
      Disallow: /users
      Disallow: /mypage
      Disallow: /shelf_songs

      User-agent: GPTBot
      User-agent: ClaudeBot
      User-agent: Google-Extended
      User-agent: Applebot-Extended
      User-agent: Amazonbot
      User-agent: meta-externalagent
      User-agent: CCBot
      Allow: /$
      Disallow: /

      Sitemap: #{sitemap_index_url}
    TXT
  end
end
