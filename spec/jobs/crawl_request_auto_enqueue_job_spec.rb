require 'rails_helper'

RSpec.describe CrawlRequestAutoEnqueueJob do
  it "処理待ちが少なければ、最近の作品と人気の作品から補充する" do
    recent = create(:anime, season: Anime.seasons_until(Date.current, years: 1).last, watchers_count: 100)
    popular = create(:anime, season: "2005-spring", watchers_count: 9999)

    described_class.perform_now

    expect(CrawlRequest.pending.map(&:anime)).to include(recent, popular)
  end

  it "100 人以上の最近の作品が無ければ、空いた枠も人気の作品で埋める" do
    recent_season = Anime.seasons_until(Date.current, years: 1).last
    few = create_list(:anime, 3, season: recent_season, watchers_count: 99)
    popular = create_list(:anime, described_class::BATCH_SIZE, season: "2005-spring", watchers_count: 9999)

    described_class.perform_now

    expect(CrawlRequest.pending.map(&:anime)).to match_array(popular)
    expect(CrawlRequest.where(anime: few)).to be_empty
  end

  it "半分までは新シーズンの加わったシリーズを戻し、残りを未依頼の作品で埋める" do
    renewed = create_list(:crawl_request, described_class::BATCH_SIZE / 2 + 1, :for_series, status: :done, updated_at: 1.day.ago)
    renewed.each { |request| create(:anime, anime_series: request.anime_series, season: "2005-spring") }
    create_list(:anime, described_class::BATCH_SIZE, season: "2005-spring")

    described_class.perform_now

    expect(CrawlRequest.pending.where.not(anime_series_id: nil).count).to eq described_class::BATCH_SIZE / 2
    expect(CrawlRequest.pending.count).to eq described_class::BATCH_SIZE
  end

  it "放送前の作品は補充しない" do
    started = create(:anime, season: "2005-spring", watchers_count: 10)
    create(:anime, season: "#{Date.current.year + 1}-winter", watchers_count: 9999)

    described_class.perform_now

    expect(CrawlRequest.all.map(&:anime)).to eq [ started ]
  end

  it "処理待ちが十分にあれば何もしない" do
    create_list(:crawl_request, described_class::LOW_WATER)
    create(:anime)

    expect { described_class.perform_now }.not_to change(CrawlRequest, :count)
  end
end
