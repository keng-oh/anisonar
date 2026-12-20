require 'rails_helper'

RSpec.describe "Admin::AttributionDecisions", type: :request do
  let(:anime) { create(:anime, title: "2期") }
  let!(:moved) do
    create(:attribution_decision, result: :moved, song: create(:song, title: "付け替えた曲"), decided_at: Time.current,
                                  to_entries: [ { "anime_id" => anime.id, "song_type" => "op" } ], reason: "2期の OP")
  end
  let!(:review) { create(:attribution_decision, result: :needs_review, song: create(:song, title: "要確認の曲"), decided_at: Time.current) }
  let!(:pending_one) { create(:attribution_decision, song: create(:song, title: "判断待ちの曲")) }

  context "管理者" do
    before { sign_in create(:user, :admin) }

    it "判断済みの履歴を出し、判断待ちは既定では出さない" do
      get admin_attribution_decisions_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("付け替えた曲", "2期（OP）", "2期の OP", "要確認の曲", edit_admin_song_path(moved.song))
      expect(response.body).not_to include("判断待ちの曲")
    end

    it "result で絞り込める" do
      get admin_attribution_decisions_path(result: "needs_review")

      expect(response.body).to include("要確認の曲")
      expect(response.body).not_to include("付け替えた曲")
    end

    it "点検の一覧に要確認のバッジと履歴へのリンクが出る" do
      run = create(:data_check_run)
      link = create(:series_song, anime_series: review.anime_series, song: review.song)
      result = run.results.create!(check_key: DataChecks::SeriesAttribution::KEY, findings_count: 1)
      result.findings.create!(record: link, label: link.song.title, detail: "シリーズに直接紐づいている")
      review.update!(reason: "資料に無い")

      get admin_data_check_path(DataChecks::SeriesAttribution::KEY)

      expect(response.body).to include("要確認", "資料に無い", admin_attribution_decisions_path)
    end
  end

  it "一般ユーザーはリダイレクトされる" do
    sign_in create(:user)

    get admin_attribution_decisions_path

    expect(response).to redirect_to(root_path)
  end
end
