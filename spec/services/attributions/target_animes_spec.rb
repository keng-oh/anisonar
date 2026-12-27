require 'rails_helper'

RSpec.describe Attributions::TargetAnimes do
  it "シリーズの作品のうち放送が始まっているものを時系列で返す" do
    series = create(:anime_series)
    autumn = create(:anime, anime_series: series, season: "2025-autumn")
    winter = create(:anime, anime_series: series, season: "2025-winter")
    create(:anime, anime_series: series, season: "2026-summer")

    expect(described_class.call(series, today: Date.new(2026, 5, 1))).to eq([ winter, autumn ])
  end
end
