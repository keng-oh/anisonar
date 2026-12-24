require "rails_helper"

RSpec.describe "robots.txt", type: :request do
  it "本番では管理画面などを禁止し、sitemap の場所を示す" do
    allow(Rails.env).to receive(:production?).and_return(true)

    get "/robots.txt"

    expect(response.media_type).to eq("text/plain")
    %w[/admin /sidekiq /api /users /mypage /shelf_songs].each do |path|
      expect(response.body).to include("Disallow: #{path}\n")
    end
    expect(response.body).to include("Sitemap: http://www.example.com/sitemap.xml")
    expect(response.body.lines.map(&:chomp)).not_to include("Disallow: /")
  end

  it "本番以外ではすべての巡回を禁止する" do
    get "/robots.txt"

    expect(response.body).to include("Disallow: /\n")
    expect(response.body).not_to include("Sitemap:")
  end
end
