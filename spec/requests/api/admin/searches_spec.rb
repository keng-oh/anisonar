require "rails_helper"

RSpec.describe "管理画面の検索 API", type: :request do
  before { sign_in create(:user, :admin) }

  it "アーティストを名前・カナで探す" do
    artist = create(:artist, name: "星空うた", name_kana: "ホシゾラウタ")
    create(:artist, name: "無関係")

    %w[星空 ホシゾラ].each do |q|
      get "/api/admin/artists", params: { q: }
      expect(response.parsed_body.map { |a| a["id"] }).to eq [ artist.id ]
    end
  end

  it "シリーズを名前・英語名で探す" do
    series = create(:anime_series, name: "星空シリーズ", name_en: "Starry Series")
    create(:anime_series, name: "無関係")

    %w[星空 starry].each do |q|
      get "/api/admin/anime_series", params: { q: }
      expect(response.parsed_body.map { |s| s["id"] }).to eq [ series.id ]
    end
  end

  it "検索語が無ければ全件を返す" do
    2.times { |i| create(:anime_series, name: "シリーズ#{i}") }

    get "/api/admin/anime_series"
    expect(response.parsed_body.size).to eq 2
  end
end
