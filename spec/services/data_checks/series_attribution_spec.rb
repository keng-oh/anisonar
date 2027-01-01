require 'rails_helper'

RSpec.describe DataChecks::SeriesAttribution do
  let(:today) { Date.new(2026, 5, 1) } # 2026-spring
  let(:series) { create(:anime_series, name: "テストシリーズ") }
  let(:crawled_at) { Time.zone.local(2026, 4, 1) }

  def create_anime(season:, created_at: crawled_at - 1.day, **attrs)
    create(:anime, anime_series: series, season:, created_at:, **attrs)
  end

  def crawl_done!(target = series, at: crawled_at)
    create(:crawl_request, :for_series, anime_series: target, status: :done, updated_at: at)
  end

  def findings = described_class.call(today:)

  before { crawl_done! }

  context "数える作品が 2 つのシリーズ" do
    let!(:first) { create_anime(season: "2024-spring", title: "1期", series_order: 1) }
    let!(:second) { create_anime(season: "2025-autumn", title: "2期", series_order: 2) }

    it "シリーズに直接紐づいた曲が「シリーズに直接紐づいている」で候補に入る" do
      link = create(:series_song, anime_series: series)

      expect(findings.map(&:record)).to eq([ link ])
      expect(findings.first.label).to eq("#{link.song.title} / #{link.song.artist.name}")
      expect(findings.first.detail).to include("シリーズに直接紐づいている", "シリーズ「テストシリーズ」", "1期（2024年春）0曲、2期（2025年秋）0曲")
    end

    it "同じシリーズの作品を時系列で並べ、時期が未設定の作品は最後に出す" do
      first.update!(series_order: nil, season: nil)
      second.update!(series_order: nil)
      create_anime(season: "2025-winter", title: "0期")
      create(:series_song, anime_series: series)

      expect(findings.first.detail).to include("0期（2025年冬）0曲、2期（2025年秋）0曲、1期（時期不明）0曲")
    end

    it "曲が 1 作品にだけ紐づいていれば、その作品の曲が「1 作品に偏っている」で候補に入る" do
      links = create_list(:anime_song, 2, anime: first)

      expect(findings.map(&:record)).to match_array(links)
      expect(findings.first.detail).to include("1 作品に偏っている", "今の紐づけ先: 1期", "1期（2024年春）2曲")
    end

    it "曲が 2 作品に分かれて紐づいていれば候補に入らない" do
      create(:anime_song, anime: first)
      create(:anime_song, anime: second)

      expect(findings).to be_empty
    end

    it "片方が放送前（来年）なら数える作品が 1 つになり候補に入らない" do
      second.update!(season: "2027-winter")
      create(:series_song, anime_series: series)
      create(:anime_song, anime: first)

      expect(findings).to be_empty
    end

    it "片方が今年でも先のシーズンなら数えない" do
      second.update!(season: "2026-summer")
      create(:series_song, anime_series: series)

      expect(findings).to be_empty
    end

    it "片方が最後に完了したクロールより後に作られたなら数えない" do
      second.update!(created_at: crawled_at + 1.day)
      create(:series_song, anime_series: series)
      create(:anime_song, anime: first)

      expect(findings).to be_empty
    end

    it "付け替え・今のままと判断された曲は候補から外し、要確認の曲は残す" do
      moved, kept, review = create_list(:series_song, 3, anime_series: series)
      request = create(:attribution_request, anime_series: series, status: :done)
      create(:attribution_decision, attribution_request: request, song: moved.song, result: :moved)
      create(:attribution_decision, attribution_request: request, song: kept.song, result: :kept)
      create(:attribution_decision, attribution_request: request, song: review.song, result: :needs_review)

      expect(findings.map(&:record)).to eq([ review ])
    end

    it "同じ作品のほかの曲が付け替わって偏りが無くなっても、要確認の曲は紐づけを直すまで残す" do
      review, other = create_list(:anime_song, 2, anime: first)
      create(:anime_song, anime: second)
      request = create(:attribution_request, anime_series: series, status: :done)
      create(:attribution_decision, attribution_request: request, song: review.song, from_anime: first, result: :needs_review)
      create(:attribution_decision, attribution_request: request, song: other.song, from_anime: first, result: :kept)

      expect(findings.map(&:record)).to eq([ review ])
      expect(findings.first.detail).to include("付け替え先を判断できなかった", "今の紐づけ先: 1期")

      review.update!(anime: second)
      expect(findings).to be_empty
    end

    it "season が nil の作品も数える" do
      second.update!(season: nil)
      link = create(:series_song, anime_series: series)

      expect(findings.map(&:record)).to eq([ link ])
      expect(findings.first.detail).to include("2期（時期不明）")
    end
  end

  describe "管理者が登録した曲" do
    let!(:first) { create_anime(season: "2024-spring", title: "1期", series_order: 1) }
    let!(:second) { create_anime(season: "2025-autumn", title: "2期", series_order: 2) }
    let(:admin) { create(:user, :admin) }
    let(:bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }

    def admin_song = create(:song, created_by_user: admin, updated_by_user: nil)
    def ai_song = create(:song, created_by_user: bot)

    it "シリーズに直接紐づいていても候補に入らず、AI が登録した曲は入る" do
      create(:series_song, anime_series: series, song: admin_song)
      link = create(:series_song, anime_series: series, song: ai_song)

      expect(findings.map(&:record)).to eq([ link ])
    end

    it "1 作品に偏っていても候補に入らず、AI が登録した曲は入る" do
      create(:anime_song, anime: first, song: admin_song)
      link = create(:anime_song, anime: first, song: ai_song)

      expect(findings.map(&:record)).to eq([ link ])
    end

    it "過去に要確認になっていても候補に入らない" do
      review = create(:anime_song, anime: first, song: admin_song)
      create(:anime_song, anime: second, song: ai_song)
      request = create(:attribution_request, anime_series: series, status: :done)
      create(:attribution_decision, attribution_request: request, song: review.song, from_anime: first, result: :needs_review)

      expect(findings.map(&:record)).not_to include(review)
    end

    it "付け替えの依頼にも要確認にも入らない" do
      bot
      create(:series_song, anime_series: series, song: admin_song)
      create(:anime_song, anime: first, song: create(:song, created_by_user: admin, updated_by_user: admin))
      run = create(:data_check_run)
      result = run.results.create!(check_key: described_class::KEY, findings_count: 0)
      findings.each { |finding| result.findings.create!(record: finding.record, label: finding.label) }

      expect(Attributions::EnqueueService.call(run)).to eq(0)
      expect(AttributionRequest.count).to eq(0)
      expect(AttributionDecision.count).to eq(0)
    end
  end

  it "作品が 1 つだけのシリーズは候補に入らない" do
    anime = create_anime(season: "2024-spring")
    create(:series_song, anime_series: series)
    create(:anime_song, anime:)

    expect(findings).to be_empty
  end

  it "完了したクロール依頼が無いシリーズは候補に入らない" do
    other = create(:anime_series)
    create(:crawl_request, :for_series, anime_series: other, status: :failed)
    create(:anime, anime_series: other, season: "2024-spring", created_at: crawled_at - 1.day)
    create(:anime, anime_series: other, season: "2025-spring", created_at: crawled_at - 1.day)
    create(:series_song, anime_series: other)

    expect(findings).to be_empty
  end

  it "シリーズに属さない作品の曲は候補に入らない" do
    create(:anime_song, anime: create(:anime, season: "2024-spring"))

    expect(findings).to be_empty
  end
end
