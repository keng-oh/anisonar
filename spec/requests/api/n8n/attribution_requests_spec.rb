require 'rails_helper'

RSpec.describe "Api::N8n::AttributionRequests", type: :request do
  let!(:ai_bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }
  let(:headers) { { "Authorization" => "Bearer test-token" } }
  let(:series) { create(:anime_series, name: "シリーズ") }
  let!(:aired) { create(:anime, anime_series: series, title: "1期", season: "2020-spring", wikipedia_url: "https://ja.wikipedia.org/wiki/a") }
  let!(:upcoming) { create(:anime, anime_series: series, title: "次期", season: "#{Date.current.year + 1}-winter") }
  let(:request_record) { create(:attribution_request, anime_series: series) }
  let(:link) { create(:series_song, anime_series: series, song_type: :ed) }
  let!(:decision) { create(:attribution_decision, attribution_request: request_record, song: link.song, from_song_type: :ed) }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("N8N_API_TOKEN").and_return("test-token")
    allow(Attributions::SummaryNotifier).to receive(:call_if_finished)
  end

  it "トークンが無ければ 401" do
    get api_n8n_attribution_requests_path

    expect(response).to have_http_status(:unauthorized)
  end

  it "index: 付け替え先の候補（放送前を除く）と、判断待ちの曲を返す" do
    create(:attribution_decision, attribution_request: request_record, result: :kept)

    get api_n8n_attribution_requests_path, headers: headers

    json = response.parsed_body.sole
    expect(json).to include("id" => request_record.id, "status" => "pending", "anime_series" => { "id" => series.id, "name" => "シリーズ" },
                            "urls" => [ "https://ja.wikipedia.org/wiki/a" ])
    expect(json["animes"].map { |a| a["id"] }).to eq([ aired.id ])
    expect(json["animes"].first).to include("season_label" => "2020年春", "media_type" => "tv")
    expect(json["songs"]).to eq([ { "decision_id" => decision.id, "song_id" => link.song_id, "title" => link.song.title,
                                    "artist_name" => link.song.artist.name, "current" => { "anime_id" => nil, "song_type" => "ed" } } ])
  end

  it "update: failed にすると通知の判定をする" do
    patch api_n8n_attribution_request_path(request_record), params: { status: "failed", error_message: "parse error" }, headers:, as: :json

    expect(request_record.reload).to have_attributes(status: "failed", error_message: "parse error")
    expect(Attributions::SummaryNotifier).to have_received(:call_if_finished)
  end

  it "decisions: 判断を取り込み、件数を返す" do
    post decisions_api_n8n_attribution_request_path(request_record), headers:, as: :json, params: {
      items: [ { decision_id: decision.id, verdict: "move", entries: [ { anime_id: aired.id, song_type: "ed" } ], reason: "r", evidence: "e" } ]
    }

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("moved" => 1, "kept" => 0, "needs_review" => 0)
    expect(link.song.anime_songs.sole.anime).to eq(aired)
    expect(request_record.reload).to be_done
  end
end
