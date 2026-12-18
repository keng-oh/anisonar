require 'rails_helper'

RSpec.describe Reviews::Enqueuer do
  let(:kind) { Reviews::ArtistClassification::KEY }

  it "対象ごとにタスクを積み、積んだ件数を返す" do
    artists = create_list(:artist, 2)

    expect(described_class.call(kind:, targets: artists, trigger: :bulk)).to eq(2)
    expect(ReviewTask.pending.where(kind:, trigger: "bulk").map(&:target)).to match_array(artists)
  end

  it "relation も受け付ける" do
    create_list(:artist, 2)

    expect(described_class.call(kind:, targets: Artist.all, trigger: :bulk)).to eq(2)
  end

  it "処理待ち・処理中のタスクがある対象は飛ばし、終わったタスクしか無い対象は積む" do
    pending_one, processing_one, done_one = create_list(:artist, 3)
    create(:review_task, target: pending_one)
    create(:review_task, target: processing_one, status: :processing)
    create(:review_task, target: done_one, status: :done, result: :applied)

    expect(described_class.call(kind:, targets: [ pending_one, processing_one, done_one ], trigger: :scheduled)).to eq(1)
    expect(ReviewTask.active.where(target: done_one).count).to eq(1)
  end

  it "未知の種類はエラー" do
    expect { described_class.call(kind: "unknown", targets: [], trigger: :bulk) }.to raise_error(ArgumentError)
  end
end
