require 'rails_helper'

RSpec.describe ReviewTask, type: :model do
  it "同じ対象の未処理のタスクは DB でも二重に作れない" do
    task = create(:review_task)

    expect { create(:review_task, target: task.target) }.to raise_error(ActiveRecord::RecordNotUnique)
    task.update!(status: :done)
    expect { create(:review_task, target: task.target) }.not_to raise_error
  end

  it "active は処理待ちと処理中、needs_review は要確認" do
    pending_task = create(:review_task)
    processing_task = create(:review_task, status: :processing)
    review = create(:review_task, status: :done, result: :needs_review)

    expect(described_class.active).to contain_exactly(pending_task, processing_task)
    expect(described_class.needs_review).to contain_exactly(review)
  end
end
