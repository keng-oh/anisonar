require 'rails_helper'

RSpec.describe Anime, type: :model do
  describe ".seasons_until" do
    it "今のシーズンまでの直近の年のシーズンを返す（1〜3月が winter）" do
      expect(described_class.seasons_until(Date.new(2026, 2, 1), years: 1)).to eq [ "2026-winter" ]
      expect(described_class.seasons_until(Date.new(2026, 10, 1), years: 1)).to eq %w[2026-winter 2026-spring 2026-summer 2026-autumn]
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
end
