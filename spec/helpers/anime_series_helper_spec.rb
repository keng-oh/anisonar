require "rails_helper"

RSpec.describe AnimeSeriesHelper, type: :helper do
  it "#broadcast_years は、最初と最後の放送年を出す" do
    years = ->(*seasons) { helper.broadcast_years(seasons.map { |season| build(:anime, season:) }) }

    expect(years.("2023-autumn", nil, "2013-spring", "2017-")).to eq("2013〜2023年")
    expect(years.("2013-spring", "2013-autumn")).to eq("2013年")
    expect(years.(nil)).to be_nil
  end
end
