require 'rails_helper'

RSpec.describe Attributions::EnqueueService do
  let!(:ai_bot) { create(:user, email: User::AI_USER_EMAIL, role: :ai) }
  let(:run) { create(:data_check_run) }
  let(:result) { run.results.create!(check_key: DataChecks::SeriesAttribution::KEY, findings_count: 0) }
  let(:series) { create(:anime_series) }
  let(:anime) { create(:anime, anime_series: series) }

  before do
    allow(Attributions::SummaryNotifier).to receive(:call_if_finished)
  end

  def finding_for(link)
    result.findings.create!(record: link, label: "x")
  end

  it "候補からシリーズごとに依頼と、判断待ちの行を作る" do
    series_link = create(:series_song, anime_series: series, song_type: :ed, song: create(:song, updated_by_user: ai_bot))
    anime_link = create(:anime_song, anime:, song_type: :op)
    other_series_link = create(:series_song)
    [ series_link, anime_link, other_series_link ].each { |link| finding_for(link) }

    expect(described_class.call(run)).to eq(2)

    request = AttributionRequest.find_by!(anime_series: series)
    expect(request).to have_attributes(status: "pending", data_check_run: run)
    expect(request.decisions.map { |d| [ d.song, d.from_anime_id, d.from_song_type, d.result ] }).to contain_exactly(
      [ series_link.song, nil, "ed", "pending" ], [ anime_link.song, anime.id, "op", "pending" ]
    )
    expect(Attributions::SummaryNotifier).to have_received(:call_if_finished).with(run)
  end

  it "判断が付いた曲と、終わっていない依頼にある曲は入れない" do
    settled = create(:series_song, anime_series: series)
    in_flight = create(:series_song, anime_series: series)
    [ settled, in_flight ].each { |link| finding_for(link) }
    create(:attribution_decision, attribution_request: create(:attribution_request, anime_series: series, status: :done),
                                  song: settled.song, result: :kept)
    create(:attribution_decision, attribution_request: create(:attribution_request, anime_series: series, status: :processing),
                                  song: in_flight.song)

    expect { described_class.call(run) }.not_to change(AttributionRequest, :count)
  end

  it "人が最後に編集した曲は LLM に聞かず、要確認の行を完了の依頼で作る" do
    link = create(:series_song, anime_series: series, song: create(:song, updated_by_user: create(:user, :admin)))
    finding_for(link)

    described_class.call(run)

    request = AttributionRequest.sole
    expect(request).to be_done
    expect(request.decisions.sole).to have_attributes(result: "needs_review", reason: described_class::HUMAN_EDITED_REASON, created_by_user: ai_bot)
  end

  it "候補が無ければ依頼を作らず、通知もしない" do
    result

    expect(described_class.call(run)).to eq(0)
    expect(Attributions::SummaryNotifier).not_to have_received(:call_if_finished)
  end

  it "項目が失敗していれば何もしない" do
    finding_for(create(:series_song, anime_series: series))
    result.update!(error_message: "boom")

    expect(described_class.call(run)).to eq(0)
  end
end
