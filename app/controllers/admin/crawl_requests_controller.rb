module Admin
  class CrawlRequestsController < BaseController
    BULK_RETRY_LIMIT = 50

    # 完了・失敗した依頼を処理待ちに戻し、n8n にやり直させる
    def retry
      @crawl_request = CrawlRequest.find(params[:id])
      message =
        if CrawlRequests::RetryService.call(requests: [ @crawl_request ]).any?
          { notice: "「#{@crawl_request.target_label}」を処理待ちに戻しました" }
        else
          { alert: "やり直せるのは完了・失敗した依頼だけです" }
        end
      redirect_to crawl_requests_admin_integrations_path(list_params), message
    end

    # チェックした依頼、または絞り込んだ結果（視聴者数の多い順に最大 BULK_RETRY_LIMIT 件）を処理待ちに戻す。
    # 絞り込み結果では放送前の作品を除く（チェックして選んだものは、人の判断を優先して戻す）
    def bulk_retry
      requests =
        if params[:scope] == "filtered"
          CrawlRequest.filter_by(status: params[:status].presence || "pending", q: params[:q], crawled_before: params[:crawled_before])
                      .finished.with_started_anime.by_popularity.limit(BULK_RETRY_LIMIT)
        elsif params[:crawl_request_ids].present?
          CrawlRequest.where(id: params[:crawl_request_ids]).finished.by_popularity
        else
          return redirect_to crawl_requests_admin_integrations_path(list_params), alert: "やり直すクロール依頼を選んでください"
        end

      # 更新時の検証が作品を読むので、まとめて読み込んでおく
      retried = CrawlRequests::RetryService.call(requests: requests.includes(:anime, :anime_series))
      # 件数が大きく減るので、1ページ目に戻す
      redirect_to crawl_requests_admin_integrations_path(list_params.except("page")), notice: "#{retried.size} 件を処理待ちに戻しました"
    end

    def destroy
      @crawl_request = CrawlRequest.find(params[:id])
      @crawl_request.destroy!
      redirect_to crawl_requests_admin_integrations_path(list_params), notice: "クロール依頼を削除しました"
    end

    private

      # 状態・検索語・日付・ページを保って一覧に戻す
      def list_params
        params.permit(:status, :q, :crawled_before, :page).to_h
      end
  end
end
