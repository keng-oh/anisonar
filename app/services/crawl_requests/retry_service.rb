module CrawlRequests
  # 完了・失敗の依頼を処理待ちに戻し、n8n にもう一度クロールさせる。処理待ち・クロール中の依頼は飛ばす。
  class RetryService
    def self.call(...) = new(...).call

    # @param requests [Enumerable<CrawlRequest>] この順に戻す
    def initialize(requests:)
      @requests = requests
    end

    # @return [Array<CrawlRequest>] 処理待ちに戻した依頼
    def call
      # n8n には updated_at の順に渡るので、まとめて更新せず1件ずつ更新して、渡された順を残す
      @requests.select(&:finished?).each do |request|
        request.update!(status: :pending, error_message: nil)
      end
    end
  end
end
