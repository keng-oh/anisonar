require 'rails_helper'

RSpec.describe CrawlRequests::RetryService do
  def request_with(status, **attrs)
    create(:crawl_request, status: status, updated_at: 1.day.ago, **attrs)
  end

  it "完了・失敗の依頼を処理待ちに戻してエラーを消し、戻した依頼を返す" do
    done = request_with(:done)
    failed = request_with(:failed, error_message: "timeout")

    result = described_class.call(requests: [ done, failed ])

    expect(result).to eq [ done, failed ]
    [ done, failed ].each do |request|
      expect(request.reload).to have_attributes(status: "pending", error_message: nil)
      expect(request.updated_at).to be > 1.minute.ago
    end
  end

  it "処理待ち・クロール中は飛ばし、何も変えない" do
    pending = request_with(:pending)
    crawling = request_with(:crawling)
    done = request_with(:done)
    before = [ pending, crawling ].map { |r| r.reload.attributes }

    result = described_class.call(requests: [ pending, crawling, done ])

    expect(result).to eq [ done ]
    expect([ pending, crawling ].map { |r| r.reload.attributes }).to eq before
  end

  it "渡された順に更新日時が新しくなる" do
    requests = Array.new(3) { request_with(:done) }
    order = [ requests[2], requests[0], requests[1] ]

    described_class.call(requests: order)

    expect(CrawlRequest.order(:updated_at, :id).to_a).to eq order
  end

  it "relation の並び順（視聴者数の順）を保って戻す" do
    low = create(:crawl_request, anime: create(:anime, watchers_count: 1), status: :done)
    high = create(:crawl_request, anime: create(:anime, watchers_count: 100), status: :failed)

    described_class.call(requests: CrawlRequest.finished.by_popularity)

    expect(CrawlRequest.order(:updated_at, :id).to_a).to eq [ high, low ]
  end

  it "空なら何もしない" do
    expect(described_class.call(requests: [])).to be_empty
  end
end
