require 'rails_helper'

RSpec.describe "Api::N8n::CrawlRequests", type: :request do
  let(:headers) { { "Authorization" => "Bearer test-token" } }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("N8N_API_TOKEN").and_return("test-token")
  end

  def returned_ids(**params)
    get api_n8n_crawl_requests_path, params: params, headers: headers
    response.parsed_body.map { |r| r["id"] }
  end

  describe "GET index" do
    it "処理待ちにした順（更新日時の古い順）に返す。作成日時の順ではない" do
      requeued = create(:crawl_request, created_at: 3.days.ago, updated_at: 1.minute.ago)
      waiting = create(:crawl_request, created_at: 2.days.ago, updated_at: 2.hours.ago)
      newest = create(:crawl_request, created_at: 1.day.ago, updated_at: 1.hour.ago)
      create(:crawl_request, status: :done)

      expect(returned_ids).to eq [ waiting.id, newest.id, requeued.id ]
      expect(returned_ids(limit: 1)).to eq [ waiting.id ]
    end

    it "更新日時が同じなら id の順" do
      time = 1.hour.ago
      first = create(:crawl_request, created_at: 1.day.ago, updated_at: time)
      second = create(:crawl_request, created_at: 2.days.ago, updated_at: time)

      expect(returned_ids).to eq [ first.id, second.id ]
    end

    it "やり直した依頼は、待っている依頼を追い越さない" do
      sign_in create(:user, :admin)
      old_done = create(:crawl_request, status: :done, created_at: 3.days.ago, updated_at: 3.days.ago)
      waiting = create(:crawl_request, created_at: 1.day.ago, updated_at: 1.day.ago)

      post retry_admin_crawl_request_path(old_done)

      expect(returned_ids).to eq [ waiting.id, old_done.id ]
    end

    it "まとめて戻した依頼は、待っている依頼の後に視聴者数の多い順で返す" do
      sign_in create(:user, :admin)
      low = create(:crawl_request, anime: create(:anime, watchers_count: 1), status: :done, created_at: 3.days.ago)
      high = create(:crawl_request, anime: create(:anime, watchers_count: 100), status: :done, created_at: 2.days.ago)
      waiting = create(:crawl_request, created_at: 1.day.ago, updated_at: 1.day.ago)

      post bulk_retry_admin_crawl_requests_path, params: { scope: "filtered", status: "done" }

      expect(returned_ids).to eq [ waiting.id, high.id, low.id ]
    end

    it "レスポンスの形は変わらない" do
      series = create(:anime_series, name: "星空シリーズ")
      anime = create(:anime, title: "星空", anime_series: series, season: "2025-spring", series_order: 1,
                             wikipedia_url: "https://ja.wikipedia.org/wiki/星空")
      request = create(:crawl_request, :for_series, anime_series: series)

      get api_n8n_crawl_requests_path, headers: headers

      expect(response.parsed_body).to eq([ {
        "id" => request.id,
        "urls" => [ "https://ja.wikipedia.org/wiki/星空" ],
        "status" => "pending",
        "error_message" => nil,
        "anime_series" => { "id" => series.id, "name" => "星空シリーズ" },
        "animes" => [ { "id" => anime.id, "title" => "星空", "season" => "2025-spring", "season_label" => "2025年春", "series_order" => 1 } ]
      } ])
    end

    it "トークンが無ければ 401" do
      get api_n8n_crawl_requests_path

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "PATCH update" do
    let(:crawl_request) { create(:crawl_request) }

    it "status と error_message を更新する" do
      patch "/api/n8n/crawl_requests/#{crawl_request.id}", params: { status: "failed", error_message: "取得できない" }, headers: headers

      expect(response).to have_http_status(:ok)
      expect(crawl_request.reload).to have_attributes(status: "failed", error_message: "取得できない")
    end

    it "enum に無い status は 422 とエラーを返し、更新しない" do
      patch "/api/n8n/crawl_requests/#{crawl_request.id}", params: { status: "unknown" }, headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"]).to be_present
      expect(crawl_request.reload).to be_pending
    end
  end
end
