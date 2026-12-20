require 'rails_helper'

RSpec.describe Reviews::ResultImporter do
  let!(:ai_bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }
  let(:task) { create(:review_task, status: :processing) }
  let(:params) do
    { "artist_type" => "unit", "relations" => [], "confidence" => "high", "reason" => "ユニットの記事がある",
      "evidence" => "日本の音楽ユニット", "sources" => [ "https://ja.wikipedia.org/wiki/x" ] }
  end

  it "回答を保存し、適用してタスクを done にする" do
    described_class.call(task, params)

    task.reload
    expect(task).to be_done
    expect(task.result).to eq("applied")
    expect(task.proposal).to include("artist_type" => "unit", "relations" => [], "confidence" => "high")
    expect(task).to have_attributes(confidence: "high", reason: "ユニットの記事がある", evidence: "日本の音楽ユニット",
                                    sources: [ "https://ja.wikipedia.org/wiki/x" ])
    expect(task.decided_at).to be_present
    expect(task.applied_changes["artist"]).to eq("artist_type" => %w[person unit])
    expect(task.target.reload).to be_unit
  end

  it "要確認なら reason にどの条件で外れたかが入る" do
    described_class.call(task, params.merge("confidence" => "low"))

    expect(task.reload.result).to eq("needs_review")
    expect(task.reason).to include("確度")
  end

  it "適用中の例外は needs_review にして報告する" do
    allow(Reviews::ArtistClassification).to receive(:apply).and_raise("boom")
    expect(Rails.error).to receive(:report)

    described_class.call(task, params)

    expect(task.reload).to be_done
    expect(task.result).to eq("needs_review")
    expect(task.reason).to include("boom")
  end
end
