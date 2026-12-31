require 'rails_helper'

RSpec.describe CrawlRequests::NewSeasonRetryService do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 1, 12) }
  let(:crawled_at) { Time.zone.local(2026, 6, 1) }

  def series_request(crawled_at: self.crawled_at, status: :done)
    create(:crawl_request, :for_series, status: status, updated_at: crawled_at)
  end

  def add_anime(request, season:, created_at: Time.zone.local(2020, 1, 1), **attrs)
    create(:anime, anime_series: request.anime_series, season: season, created_at: created_at, **attrs)
  end

  def call(limit: 10, now: self.now) = travel_to(now) { described_class.call(limit: limit) }

  it "クロールの後に登録された、曲の無い作品があるシリーズを処理待ちに戻す" do
    request = series_request
    add_anime(request, season: "2010-spring", created_at: crawled_at + 1.day)

    expect(call).to eq [ request ]
    expect(request.reload).to be_pending
  end

  it "失敗した依頼も戻す" do
    request = series_request(status: :failed)
    add_anime(request, season: "2026-summer")

    expect(call).to eq [ request ]
  end

  it "クロールの時点で放送前だった作品は、シーズンの開始から 30 日たつと対象になる" do
    request = series_request
    add_anime(request, season: "2026-autumn") # 10/1 開始

    expect(call(now: Time.zone.local(2026, 10, 30, 23))).to be_empty
    expect(call(now: Time.zone.local(2026, 10, 31, 1))).to eq [ request ]
  end

  it "放送前の作品、クロールの時点で集められた作品、曲のある作品では戻さない" do
    add_anime(series_request, season: "2027-winter", created_at: crawled_at + 1.day)
    add_anime(series_request, season: "2020-spring")
    add_anime(series_request, season: nil)
    create(:anime_song, anime: add_anime(series_request, season: "2026-summer"))

    expect(call).to be_empty
  end

  it "年だけの作品は、その年の最後の季節とみなす" do
    request = series_request
    add_anime(request, season: "2026-")

    expect(call(now: Time.zone.local(2026, 10, 15))).to be_empty
    expect(call).to eq [ request ]
  end

  it "処理待ち・クロール中の依頼と、作品単体の依頼は対象にしない" do
    add_anime(series_request(status: :pending), season: "2026-summer")
    add_anime(series_request(status: :crawling), season: "2026-summer")
    create(:crawl_request, status: :done, updated_at: crawled_at, anime: create(:anime, season: "2026-summer"))

    expect(call).to be_empty
  end

  it "再クロールで曲が見つからなくても、同じ作品のためにもう一度戻さない" do
    request = series_request
    add_anime(request, season: "2026-summer")
    call
    travel_to(now + 1.hour) { request.reload.update!(status: :done) }

    expect(call(now: now + 60.days)).to be_empty
  end

  it "視聴者数の多い順に、上限まで戻す" do
    low, high, middle = [ 1, 100, 10 ].map do |watchers|
      series_request.tap { |request| add_anime(request, season: "2026-summer", watchers_count: watchers) }
    end

    expect(call(limit: 2)).to eq [ high, middle ]
    expect(low.reload).to be_done
  end
end
