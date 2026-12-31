require "rails_helper"

RSpec.describe Notifications::Broadcaster do
  let(:ntfy) { instance_double(Notifications::Channels::Ntfy, notify: nil) }
  let(:discord) { instance_double(Notifications::Channels::Discord, notify: nil) }

  before do
    allow(Notifications::Channels::Ntfy).to receive(:new).and_return(ntfy)
    allow(Notifications::Channels::Discord).to receive(:new).and_return(discord)
  end

  it "全部の通知先へ、同じ内容を送る" do
    described_class.notify("本文", title: "題名", priority: "default")

    expect([ ntfy, discord ]).to all(have_received(:notify).with("本文", title: "題名", priority: "default"))
  end

  it "想定外のエラーは、題名と優先度をチャネルの既定に任せて送る。捕捉済みのエラーは送らない" do
    Notifications::ErrorReporter.report(RuntimeError.new("boom"), handled: false, context: { job_class: "SomeJob" })
    Notifications::ErrorReporter.report(RuntimeError.new("handled"), handled: true)

    expect([ ntfy, discord ]).to all(have_received(:notify).once.with("[Anisonar] (SomeJob) RuntimeError: boom"))
  end
end
