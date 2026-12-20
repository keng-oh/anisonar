require 'rails_helper'

RSpec.describe "Api::N8n::ReviewTasks", type: :request do
  let!(:ai_bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }
  let(:headers) { { "Authorization" => "Bearer test-token" } }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("N8N_API_TOKEN").and_return("test-token")
  end

  it "トークンが無ければ 401" do
    get api_n8n_review_tasks_path

    expect(response).to have_http_status(:unauthorized)
  end

  describe "GET index" do
    it "処理待ちのタスクを古い順に、判定の材料付きで返す" do
      older = create(:review_task, created_at: 2.hours.ago)
      create(:review_task, created_at: 1.hour.ago)
      create(:review_task, status: :done)

      get api_n8n_review_tasks_path, params: { kind: "artist_classification", limit: 1 }, headers: headers

      json = response.parsed_body
      expect(json.size).to eq(1)
      expect(json.first).to include("id" => older.id, "kind" => "artist_classification", "status" => "pending")
      expect(json.first["payload"]["artist"]["id"]).to eq(older.target_id)
    end
  end

  describe "PATCH update" do
    it "status と error_message を更新する" do
      task = create(:review_task)

      patch api_n8n_review_task_path(task), params: { status: "failed", error_message: "timeout" }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(task.reload).to have_attributes(status: "failed", error_message: "timeout")
    end

    it "不正な status は 422" do
      task = create(:review_task)

      patch api_n8n_review_task_path(task), params: { status: "unknown" }, headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "POST result" do
    it "判定を取り込み、結果を返す" do
      task = create(:review_task, status: :processing)

      post result_api_n8n_review_task_path(task), headers: headers, as: :json, params: {
        artist_type: "unit", relations: [], confidence: "high", reason: "r", evidence: "日本の音楽ユニット", sources: [ "https://example.com" ]
      }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("result" => "applied")
      expect(task.reload).to be_done
      expect(task.proposal).to include("artist_type" => "unit", "relations" => [], "confidence" => "high")
    end
  end
end
