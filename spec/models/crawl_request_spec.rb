require 'rails_helper'

RSpec.describe CrawlRequest, type: :model do
  describe "#target_urls" do
    it "アニメのwikipedia_urlとofficial_site_urlを返す" do
      anime = create(:anime, wikipedia_url: "https://ja.wikipedia.org/wiki/作品", official_site_url: "https://example.com/")
      request = create(:crawl_request, anime: anime)

      expect(request.target_urls).to contain_exactly("https://ja.wikipedia.org/wiki/作品", "https://example.com/")
    end

    it "未設定のURLを取り除く" do
      anime = create(:anime, wikipedia_url: nil, official_site_url: "https://example.com/")
      request = create(:crawl_request, anime: anime)

      expect(request.target_urls).to eq([ "https://example.com/" ])
    end

    # シリーズ依頼では所属アニメ全ての公式サイトが集まるため、
    # スキーム・末尾スラッシュ違いの重複が特に発生しやすい
    it "シリーズ内でスキーム・末尾スラッシュ違いの重複を寄せる" do
      series = create(:anime_series)
      create(:anime, anime_series: series, official_site_url: "http://re-zero-anime.jp/", wikipedia_url: nil)
      create(:anime, anime_series: series, official_site_url: "https://re-zero-anime.jp", wikipedia_url: nil)
      create(:anime, anime_series: series, official_site_url: "http://re-zero-anime.jp/tv/", wikipedia_url: nil)
      request = create(:crawl_request, :for_series, anime_series: series)

      expect(request.target_urls).to contain_exactly("https://re-zero-anime.jp", "http://re-zero-anime.jp/tv/")
    end
  end

  describe "#target_animes" do
    it "シリーズの作品を時系列で返す" do
      series = create(:anime_series)
      autumn = create(:anime, anime_series: series, season: "2025-autumn")
      winter = create(:anime, anime_series: series, season: "2025-winter")
      request = create(:crawl_request, :for_series, anime_series: series)

      expect(request.target_animes).to eq([ winter, autumn ])
    end
  end

  describe ".search_target" do
    it "アニメの依頼とシリーズの依頼の両方を作品名で探せる" do
      for_anime = create(:crawl_request, anime: create(:anime, title: "星空ロケット"))
      for_series = create(:crawl_request, :for_series, anime_series: create(:anime_series, name: "星空シリーズ"))
      create(:crawl_request, anime: create(:anime, title: "無関係"))

      expect(described_class.search_target("星空")).to contain_exactly(for_anime, for_series)
    end

    it "シリーズの依頼をシリーズの英語名でも探せる" do
      for_series = create(:crawl_request, :for_series, anime_series: create(:anime_series, name: "星空シリーズ", name_en: "Starry"))

      expect(described_class.search_target("starry")).to contain_exactly(for_series)
    end

    it "状態の絞り込みと組み合わせられる" do
      done = create(:crawl_request, anime: create(:anime, title: "星空A"), status: :done)
      create(:crawl_request, anime: create(:anime, title: "星空B"), status: :pending)

      expect(described_class.where(status: :done).search_target("星空")).to contain_exactly(done)
    end
  end

  def anime_request(status: :done, season: "2000-spring", watchers: 0, **attrs)
    create(:crawl_request, anime: create(:anime, season: season, watchers_count: watchers), status: status, **attrs)
  end

  # animes は [ season, watchers_count ] の並び
  def series_request(*animes, status: :done, **attrs)
    series = create(:anime_series)
    animes.each { |season, watchers| create(:anime, anime_series: series, season: season, watchers_count: watchers) }
    create(:crawl_request, :for_series, anime_series: series, status: status, **attrs)
  end

  describe ".finished" do
    it "完了と失敗だけを返す" do
      done = anime_request(status: :done)
      failed = anime_request(status: :failed)
      anime_request(status: :pending)
      anime_request(status: :crawling)

      expect(described_class.finished).to contain_exactly(done, failed)
    end
  end

  describe ".crawled_before" do
    let(:date) { Date.new(2026, 5, 1) }
    let(:midnight) { Time.find_zone!("Asia/Tokyo").local(2026, 5, 1) }

    it "指定日の 0:00 JST より前だけを返す（ちょうどは含まない）" do
      just_before = anime_request(status: :done, updated_at: midnight - 1.second)
      old_failed = anime_request(status: :failed, updated_at: midnight - 30.days)
      anime_request(status: :done, updated_at: midnight)
      anime_request(status: :done, updated_at: midnight + 1.second)

      expect(described_class.crawled_before(date)).to contain_exactly(just_before, old_failed)
    end

    it "古くても処理待ち・クロール中は含まない" do
      anime_request(status: :pending, updated_at: midnight - 1.day)
      anime_request(status: :crawling, updated_at: midnight - 1.day)

      expect(described_class.crawled_before(date)).to be_empty
    end
  end

  describe ".with_started_anime" do
    let(:future) { "#{Date.current.year + 2}-spring" }

    it "放送が始まっている作品が1つ以上ある依頼だけを返す" do
      started = anime_request(season: "2000-spring")
      no_season = anime_request(season: nil)
      year_only = anime_request(season: "2000-")
      mixed = series_request([ "2000-spring", 0 ], [ future, 0 ])
      anime_request(season: future)
      series_request([ future, 0 ], [ future, 0 ])
      series_request

      expect(described_class.with_started_anime).to contain_exactly(started, no_season, year_only, mixed)
    end
  end

  describe ".by_popularity" do
    it "視聴者数の多い順に並べる（シリーズは所属作品の最大値。合計ではない）" do
      middle = anime_request(watchers: 500)
      series_top = series_request([ "2000-spring", 10 ], [ "2001-spring", 900 ])
      series_low = series_request([ "2000-spring", 300 ], [ "2001-spring", 300 ])
      top = anime_request(watchers: 1000)

      expect(described_class.by_popularity.to_a).to eq [ top, series_top, middle, series_low ]
    end

    it "所属作品の無いシリーズは 0 とみなして最後にする" do
      empty = series_request
      one = anime_request(watchers: 1)

      expect(described_class.by_popularity.to_a).to eq [ one, empty ]
    end

    it "同数は id の順" do
      first = series_request
      second = anime_request(watchers: 0)
      third = series_request([ "2000-spring", 0 ])

      expect(described_class.by_popularity.to_a).to eq [ first, second, third ]
    end

    it "絞り込みと件数の制限を併用できる" do
      anime_request(watchers: 100, status: :pending)
      best = anime_request(watchers: 50)
      anime_request(watchers: 10)

      expect(described_class.finished.with_started_anime.by_popularity.limit(1).to_a).to eq [ best ]
    end
  end
end
