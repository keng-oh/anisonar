require "rails_helper"

RSpec.describe AnimeSeriesHelper, type: :helper do
  it "#broadcast_years は、最初と最後の放送年を出す" do
    years = ->(*seasons) { helper.broadcast_years(seasons.map { |season| build(:anime, season:) }) }

    expect(years.("2023-autumn", nil, "2013-spring", "2017-")).to eq("2013〜2023年")
    expect(years.("2013-spring", "2013-autumn")).to eq("2013年")
    expect(years.(nil)).to be_nil
  end

  it "#short_work_title は、作品名の先頭からシリーズの名前を省く。省けない作品は作品名のまま" do
    {
      [ "進撃の巨人", "進撃の巨人 Season 3 Part.1" ] => "Season 3 Part.1",
      [ "進撃の巨人", "進撃の巨人　〜クロニクル〜" ] => "〜クロニクル〜",
      [ "ソードアート・オンライン", "ソードアート・オンラインII" ] => "II",
      [ "CLANNAD", "CLANNAD〜AFTER STORY〜" ] => "〜AFTER STORY〜",
      [ "進撃の巨人", "進撃の巨人" ] => "進撃の巨人",
      [ "進撃の巨人", "劇場版 進撃の巨人" ] => "劇場版 進撃の巨人",
      [ "K", "KING" ] => "KING",
      [ "けいおん!", "けいおん!!" ] => "けいおん!!"
    }.each do |(series, title), expected|
      expect(helper.short_work_title(build(:anime, title:), build(:anime_series, name: series))).to eq(expected)
    end
  end
end
