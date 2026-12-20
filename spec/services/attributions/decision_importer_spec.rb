require 'rails_helper'

RSpec.describe Attributions::DecisionImporter do
  let!(:ai_bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }
  let(:series) { create(:anime_series) }
  let!(:first) { create(:anime, anime_series: series, season: "2020-spring") }
  let!(:second) { create(:anime, anime_series: series, season: "2021-spring") }
  let(:run) { create(:data_check_run) }
  let(:request) { create(:attribution_request, anime_series: series, data_check_run: run, status: :processing) }
  let(:song) { create(:song) }

  before { allow(Attributions::SummaryNotifier).to receive(:call_if_finished) }

  def import(*items) = described_class.call(request, items)

  context "シリーズに直接紐づいた曲" do
    let!(:series_link) { create(:series_song, anime_series: series, song:) }
    let!(:decision) { create(:attribution_decision, attribution_request: request, song:) }

    it "move: このシリーズの紐づけを消し、指定した作品に指定の種別で紐づける" do
      other_series_link = create(:series_song, song:)
      other_anime_link = create(:anime_song, song:)

      counts = import({ decision_id: decision.id, verdict: "move", entries: [ { anime_id: second.id, song_type: "ed" } ],
                        reason: "2期の ED", evidence: "エンディングテーマ「曲」" })

      expect(counts).to eq("moved" => 1, "kept" => 0, "needs_review" => 0)
      expect(SeriesSong.exists?(series_link.id)).to be false
      expect(song.anime_songs.find_by(anime: second)).to be_song_ed
      expect(SeriesSong.exists?(other_series_link.id)).to be true
      expect(AnimeSong.exists?(other_anime_link.id)).to be true
      expect(song.reload.updated_by_user).to eq(ai_bot)
      expect(decision.reload).to have_attributes(result: "moved", reason: "2期の ED", evidence: "エンディングテーマ「曲」",
                                                 created_by_user: ai_bot, to_entries: [ { "anime_id" => second.id, "song_type" => "ed" } ])
      expect(decision.decided_at).to be_present
      expect(request.reload).to be_done
      expect(Attributions::SummaryNotifier).to have_received(:call_if_finished).with(run)
    end

    it "複数の作品に紐づけられる" do
      import({ decision_id: decision.id, verdict: "move", entries: [ { anime_id: first.id, song_type: "op" }, { anime_id: second.id, song_type: "op" } ] })

      expect(song.anime_songs.map(&:anime)).to contain_exactly(first, second)
    end

    [
      [ "シリーズ外の作品", -> { [ { anime_id: create(:anime).id, song_type: "op" } ] }, "候補に無い" ],
      [ "放送前の作品", -> { [ { anime_id: create(:anime, anime_series: series, season: "#{Date.current.year + 1}-winter").id, song_type: "op" } ] }, "候補に無い" ],
      [ "不正な種別", -> { [ { anime_id: second.id, song_type: "theme" } ] }, "種別が不正" ],
      [ "空の entries", -> { [] }, "空" ]
    ].each do |label, entries, reason|
      it "#{label}なら紐づけを変えずに needs_review" do
        import({ decision_id: decision.id, verdict: "move", entries: instance_exec(&entries) })

        expect(decision.reload.result).to eq("needs_review")
        expect(decision.reason).to include(reason)
        expect(SeriesSong.exists?(series_link.id)).to be true
        expect(song.anime_songs).to be_empty
      end
    end

    it "keep は今のまま、unknown は要確認" do
      other = create(:attribution_decision, attribution_request: request, song: create(:series_song, anime_series: series).song)

      counts = import({ decision_id: decision.id, verdict: "keep" }, { decision_id: other.id, verdict: "unknown", reason: "資料に無い" })

      expect(counts).to eq("moved" => 0, "kept" => 1, "needs_review" => 1)
      expect(other.reload.reason).to eq("資料に無い")
      expect(SeriesSong.exists?(series_link.id)).to be true
    end

    it "回答の無い行は needs_review" do
      import

      expect(decision.reload).to have_attributes(result: "needs_review", reason: "LLM の回答に無い")
    end

    it "依頼の後に元の紐づけが消えていたら、書き換えずに needs_review" do
      series_link.destroy!

      import({ decision_id: decision.id, verdict: "move", entries: [ { anime_id: second.id, song_type: "op" } ] })

      expect(decision.reload).to have_attributes(result: "needs_review", reason: "依頼の後に紐づけが変わっていた")
      expect(song.anime_songs).to be_empty
    end
  end

  context "1 作品に偏っていた曲" do
    let!(:anime_link) { create(:anime_song, anime: first, song:, song_type: :op) }
    let!(:decision) { create(:attribution_decision, attribution_request: request, song:, from_anime: first) }

    it "move: 元の作品の紐づけを消して付け替える" do
      import({ decision_id: decision.id, verdict: "move", entries: [ { anime_id: second.id, song_type: "op" } ] })

      expect(AnimeSong.exists?(anime_link.id)).to be false
      expect(song.anime_songs.map(&:anime)).to eq([ second ])
    end

    it "付け替え先に元の作品が含まれれば消さずに種別を更新する" do
      import({ decision_id: decision.id, verdict: "move", entries: [ { anime_id: first.id, song_type: "insert" }, { anime_id: second.id, song_type: "op" } ] })

      expect(anime_link.reload).to be_song_insert
      expect(song.anime_songs.count).to eq(2)
    end
  end
end
