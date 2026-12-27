require 'rails_helper'

RSpec.describe CrawlRequests::BulkEnqueueService do
  let(:today) { Date.new(2026, 10, 28) }

  def anime(season:, watchers:)
    create(:anime, season: season, watchers_count: watchers)
  end

  it ":popular は未依頼のアニメを視聴者数の多い順に追加する" do
    low = anime(season: "2010-spring", watchers: 10)
    high = anime(season: "2008-autumn", watchers: 100)
    anime(season: "2009-winter", watchers: 50).tap { |a| create(:crawl_request, anime: a) }

    created = described_class.call(limit: 2, strategy: :popular, today: today)

    expect(created.map(&:anime)).to eq [ high, low ]
  end

  it ":recent は去年から今のシーズンまでの作品だけを、視聴者数の多い順に追加する（放送前は除く）" do
    old = anime(season: "2023-spring", watchers: 1000)
    last_year = anime(season: "2025-winter", watchers: 100)
    this_season = anime(season: "2026-autumn", watchers: 200)
    next_year = anime(season: "2027-winter", watchers: 500)

    created = described_class.call(limit: 10, strategy: :recent, today: today)

    expect(created.map(&:anime)).to eq [ this_season, last_year ]
    expect(created.map(&:anime)).not_to include(old, next_year)
  end

  it ":popular は放送前の作品を追加しない（件数の枠も使わない。季節の無い作品は追加する）" do
    anime(season: "2027-winter", watchers: 1000)
    anime(season: "2027-", watchers: 900)
    no_season = anime(season: nil, watchers: 20)
    this_season = anime(season: "2026-autumn", watchers: 10)

    created = described_class.call(limit: 2, strategy: :popular, today: today)

    expect(created.map(&:anime)).to eq [ no_season, this_season ]
    expect(CrawlRequest.count).to eq 2
  end

  it ":recent は視聴者数 100 人以上だけを追加する（99 人は除く）" do
    hundred = anime(season: "2026-summer", watchers: 100)
    anime(season: "2026-summer", watchers: 99)

    created = described_class.call(limit: 10, strategy: :recent, today: today)

    expect(created.map(&:anime)).to eq [ hundred ]
  end

  it ":popular は 100 人未満の作品も追加する" do
    few = anime(season: "2010-spring", watchers: 99)

    created = described_class.call(limit: 10, strategy: :popular, today: today)

    expect(created.map(&:anime)).to eq [ few ]
  end
end
