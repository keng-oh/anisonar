class RobotsController < ApplicationController
  # 本番だけ検索エンジンに巡回させる。ステージなどは全面禁止にして、検索結果に出ないようにする
  def show
    expires_in 1.hour, public: true
    render plain: Rails.env.production? ? production_body : "User-agent: *\nDisallow: /\n"
  end

  private

  def production_body
    <<~TXT
      User-agent: *
      Disallow: /admin
      Disallow: /sidekiq
      Disallow: /api
      Disallow: /users
      Disallow: /mypage
      Disallow: /shelf_songs

      Sitemap: #{sitemap_index_url}
    TXT
  end
end
