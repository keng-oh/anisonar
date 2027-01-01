require 'rails_helper'

RSpec.describe Anime, type: :model do
  describe ".seasons_until" do
    it "今のシーズンまでの直近の年のシーズンを返す（1〜3月が winter）" do
      expect(described_class.seasons_until(Date.new(2026, 2, 1), years: 1)).to eq [ "2026-winter" ]
      expect(described_class.seasons_until(Date.new(2026, 10, 1), years: 1)).to eq %w[2026-winter 2026-spring 2026-summer 2026-autumn]
    end
  end

  describe ".season_start_date" do
    it "季節の最初の日を返す。年だけならその年の最後の季節、未設定なら nil" do
      expect(described_class.season_start_date("2026-winter")).to eq Date.new(2026, 1, 1)
      expect(described_class.season_start_date("2026-summer")).to eq Date.new(2026, 7, 1)
      expect(described_class.season_start_date("2026-")).to eq Date.new(2026, 10, 1)
      expect(described_class.season_start_date(nil)).to be_nil
    end
  end

  describe ".season_started?" do
    let(:today) { Date.new(2026, 5, 1) } # 2026-spring

    it "今のシーズンまでは始まっていて、先のシーズンは始まっていない" do
      expect(described_class.season_started?("2025-autumn", today)).to be true
      expect(described_class.season_started?("2026-winter", today)).to be true
      expect(described_class.season_started?("2026-spring", today)).to be true
      expect(described_class.season_started?("2026-summer", today)).to be false
      expect(described_class.season_started?("2027-winter", today)).to be false
    end

    it "季節が無い・未設定は、年が今年以前なら始まっているとみなす" do
      expect(described_class.season_started?(nil, today)).to be true
      expect(described_class.season_started?("2026-", today)).to be true
      expect(described_class.season_started?("2027-", today)).to be false
    end
  end

  describe ".season_started" do
    let(:today) { Date.new(2026, 5, 1) } # 2026-spring

    it "放送前の作品を除き、今のシーズンまで・nil・年だけの値は残す" do
      started = [ "2000-winter", "2025-autumn", "2026-winter", "2026-spring", "2026-", nil ].map { |s| create(:anime, season: s) }
      [ "2026-summer", "2026-autumn", "2027-winter", "2027-" ].each { |s| create(:anime, season: s) }

      expect(described_class.season_started(today)).to match_array(started)
    end

    it "日付を省くと今日を基準にする" do
      past = create(:anime, season: "2000-spring")
      create(:anime, season: "#{Date.current.year + 1}-winter")

      expect(described_class.season_started).to contain_exactly(past)
    end

    it "ほかのスコープと併用できる" do
      hit = create(:anime, title: "星空A", season: nil)
      create(:anime, title: "星空B", season: "2027-spring")
      create(:anime, title: "海辺", season: "2020-spring")

      expect(described_class.search("星空").season_started(today)).to contain_exactly(hit)
    end
  end

  describe "クロール依頼のスコープ" do
    let(:series) { create(:anime_series) }
    let!(:in_requested_series) { create(:anime, anime_series: series) }
    let!(:requested) { create(:anime) }
    let!(:fresh) { create(:anime) }

    before do
      create(:crawl_request, :for_series, anime_series: series, status: :failed)
      create(:crawl_request, anime: requested, status: :pending)
    end

    it "without_crawl_request は、自身にもシリーズにも依頼が無いアニメ" do
      expect(described_class.without_crawl_request).to contain_exactly(fresh)
    end

    it "with_crawl_status は、自身かシリーズへの依頼の状態で絞り込む" do
      expect(described_class.with_crawl_status("failed")).to contain_exactly(in_requested_series)
      expect(described_class.with_crawl_status(%w[pending crawling])).to contain_exactly(requested)
    end
  end

  describe "season_year / season_name" do
    it "season を年と季節に分けて返す" do
      anime = build(:anime, season: "2025-spring")
      expect([ anime.season_year, anime.season_name ]).to eq([ "2025", "spring" ])
      expect(build(:anime, season: "2025-").season_name).to be_nil
      expect(build(:anime, season: nil).season_year).to be_nil
    end

    it "年と季節から season を組み立てる" do
      anime = build(:anime)
      anime.assign_attributes(season_year: "2025", season_name: "spring")
      expect(anime.season).to eq("2025-spring")
    end

    it "年だけなら 2025- の形になる" do
      anime = build(:anime, season: "2024-winter")
      anime.assign_attributes(season_year: "2025", season_name: "")
      expect(anime.season).to eq("2025-")
    end

    it "年が空ならシーズン未設定" do
      anime = build(:anime, season: "2024-winter")
      anime.assign_attributes(season_year: "", season_name: "spring")
      expect(anime.season).to be_nil
    end

    it "不正な季節は無視する" do
      anime = build(:anime)
      anime.assign_attributes(season_year: "2025", season_name: "monsoon")
      expect(anime.season).to eq("2025-")
    end
  end

  describe "放送時期の新しい順" do
    let(:newest_first) { %w[2026- 2026-winter 2025-autumn 2025-summer 2025-spring 2025-winter] }

    before { newest_first.shuffle(random: Random.new(1)).each { |season| create_list(:anime, 2, season:) } }

    it ".seasons_newest_first は、登録されている時期を重複なく返す" do
      create(:anime, season: nil)
      expect(described_class.seasons_newest_first).to eq(newest_first)
    end

    it ".newest_season_first は、時期が未設定の作品を最後にする" do
      create(:anime, season: nil)
      expect(described_class.newest_season_first.pluck(:season).uniq).to eq([ *newest_first, nil ])
    end
  end

  describe "#series_sort_key" do
    def sorted_titles = Anime.all.to_a.reverse.sort_by(&:series_sort_key).map(&:title)

    it "同じ年は冬・春・夏・秋の順、年をまたぐときは年の順に並ぶ" do
      %w[2025-autumn 2026-winter 2025-summer 2025-winter 2024-autumn 2025-spring].each { |season| create(:anime, title: season, season:) }

      expect(sorted_titles).to eq(%w[2024-autumn 2025-winter 2025-spring 2025-summer 2025-autumn 2026-winter])
    end

    it "年だけの作品はその年の最後、時期が未設定の作品は全体の最後に並ぶ" do
      create(:anime, title: "未設定", season: nil)
      create(:anime, title: "年だけ", season: "2025-")
      create(:anime, title: "翌年の冬", season: "2026-winter")
      create(:anime, title: "秋", season: "2025-autumn")

      expect(sorted_titles).to eq(%w[秋 年だけ 翌年の冬 未設定])
    end

    it "series_order があれば時期より優先し、無い作品はその後ろに並ぶ" do
      create(:anime, title: "順番なし", season: "2020-winter")
      create(:anime, title: "2番", season: "2021-winter", series_order: 2)
      create(:anime, title: "1番", season: nil, series_order: 1)

      expect(sorted_titles).to eq(%w[1番 2番 順番なし])
    end

    it "同じ時期の作品は id 順に並ぶ" do
      create(:anime, title: "B", season: "2025-winter")
      create(:anime, title: "A", season: "2025-winter")

      expect(sorted_titles).to eq(%w[B A])
    end
  end
end
