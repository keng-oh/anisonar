require 'rails_helper'

RSpec.describe "シリーズのページ", type: :request do
  it "作品を時系列で並べる" do
    series = create(:anime_series)
    unknown = create(:anime, anime_series: series, title: "時期未設定の作品", season: nil)
    autumn = create(:anime, anime_series: series, title: "秋の作品", season: "2025-autumn")
    winter = create(:anime, anime_series: series, title: "冬の作品", season: "2025-winter")

    get anime_series_path(series)

    expect(response).to have_http_status(:ok)
    links = response.parsed_body.css("a[href^='/animes/']").map { |a| a["href"] }
    expect(links).to eq([ winter, autumn, unknown ].map { |anime| anime_path(anime) })
  end
end
