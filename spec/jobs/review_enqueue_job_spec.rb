require 'rails_helper'

RSpec.describe ReviewEnqueueJob do
  it "未調査で作成から 1 日以上たち、処理待ちのタスクが無いアーティストだけを積む" do
    old = create(:artist, created_at: 2.days.ago)
    create(:artist, created_at: 1.hour.ago)
    create(:artist, created_at: 2.days.ago, classified_at: Time.current)
    create(:artist, created_at: 2.days.ago, artist_type: :joint)
    queued = create(:artist, created_at: 2.days.ago)
    create(:review_task, target: queued)

    described_class.perform_now

    expect(ReviewTask.where(trigger: "scheduled").map(&:target)).to eq([ old ])
  end

  it "要確認のアーティストは積まず、その分の枠を未調査のアーティストに回す" do
    stub_const("ReviewEnqueueJob::LIMIT", 1)
    create(:review_task, target: create(:artist, created_at: 3.days.ago), status: :done, result: :needs_review)
    unreviewed = create(:artist, created_at: 2.days.ago)

    described_class.perform_now

    expect(ReviewTask.where(trigger: "scheduled").map(&:target)).to eq([ unreviewed ])
  end

  it "失敗したタスクだけのアーティストは積む" do
    failed = create(:artist, created_at: 2.days.ago)
    create(:review_task, target: failed, status: :failed)

    described_class.perform_now

    expect(ReviewTask.where(trigger: "scheduled").map(&:target)).to eq([ failed ])
  end

  it "上限まで、作成の古い順に積む" do
    stub_const("ReviewEnqueueJob::LIMIT", 1)
    newer = create(:artist, created_at: 2.days.ago)
    older = create(:artist, created_at: 3.days.ago)

    described_class.perform_now

    expect(ReviewTask.where(trigger: "scheduled").map(&:target)).to eq([ older ])
    expect(ReviewTask.where(target: newer)).not_to exist
  end
end
