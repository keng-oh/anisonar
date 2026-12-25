require "rails_helper"

RSpec.describe "アクセス解析のタグ", type: :request do
  let(:token) { "test-token-123" }
  let(:beacon) { "static.cloudflareinsights.com/beacon.min.js" }
  let(:reload_meta) { '<meta name="turbo-visit-control" content="reload">' }

  around do |example|
    original = Rails.configuration.x.cloudflare_web_analytics_token
    Rails.configuration.x.cloudflare_web_analytics_token = configured_token
    example.run
  ensure
    Rails.configuration.x.cloudflare_web_analytics_token = original
  end

  context "トークンがあるとき" do
    let(:configured_token) { token }

    it "一般向けページに計測タグを出し、turbo-visit-control は出さない" do
      anime = create(:anime)
      series = create(:anime_series)

      [ "/", "/animes", "/animes/#{anime.id}", "/anime_series/#{series.id}", "/terms", "/privacy" ].each do |path|
        get path
        expect(response).to have_http_status(:ok), path
        expect(response.body).to include(beacon), path
        expect(response.body).to include(token), path
        expect(response.body).not_to include("turbo-visit-control"), path
      end
    end

    it "ログイン画面は計測せず、フルリロードにする" do
      get "/users/sign_in"
      expect(response.body).not_to include(beacon)
      expect(response.body).to include(reload_meta)
    end

    it "マイページは計測せず、フルリロードにする" do
      sign_in create(:user)
      get "/mypage"
      expect(response.body).not_to include(beacon)
      expect(response.body).to include(reload_meta)
    end

    it "管理画面は計測せず、フルリロードにする" do
      sign_in create(:user, :admin)
      get "/admin"
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(beacon)
      expect(response.body).to include(reload_meta)
    end
  end

  context "トークンが無いとき" do
    let(:configured_token) { nil }

    it "タグも turbo-visit-control も出さない" do
      get "/"
      expect(response.body).not_to include(beacon)
      expect(response.body).not_to include("turbo-visit-control")
    end
  end
end
