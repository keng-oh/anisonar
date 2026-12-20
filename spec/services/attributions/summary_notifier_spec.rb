require 'rails_helper'

RSpec.describe Attributions::SummaryNotifier do
  let(:ntfy) { instance_double(Notifications::Channels::Ntfy, notify: nil) }
  let(:discord) { instance_double(Notifications::Channels::Discord, notify: nil) }
  let(:run) { create(:data_check_run, started_at: Time.zone.local(2026, 11, 9, 7, 0)) }

  def notify = described_class.call_if_finished(run, ntfy:, discord:)

  it "依頼が残っていると送らない" do
    create(:attribution_request, data_check_run: run, status: :processing)

    notify

    expect(ntfy).not_to have_received(:notify)
    expect(run.reload.attribution_notified_at).to be_nil
  end

  it "すべて終わると件数入りの本文で 1 回だけ送る（失敗した依頼も数える）" do
    done = create(:attribution_request, data_check_run: run, status: :done)
    create(:attribution_decision, attribution_request: done, result: :moved)
    create(:attribution_decision, attribution_request: done, result: :moved)
    create(:attribution_decision, attribution_request: done, result: :needs_review)
    create(:attribution_request, data_check_run: run, status: :failed)

    notify
    notify

    expected = [ "帰属の付け替え（2026-11-09 の点検）", "付け替え: 2件", "今のまま: 0件", "要確認: 1件", "失敗した依頼: 1件（シリーズ）",
                 "http://example.com/admin/attribution_decisions" ].join("\n")
    expect(ntfy).to have_received(:notify).with(expected, title: "Anisonar 帰属の付け替え", priority: "default").once
    expect(discord).to have_received(:notify).with(expected, title: "Anisonar 帰属の付け替え").once
  end

  it "依頼が無い run や、run の無い依頼では送らない" do
    notify
    described_class.call_if_finished(nil, ntfy:, discord:)

    expect(ntfy).not_to have_received(:notify)
  end
end
