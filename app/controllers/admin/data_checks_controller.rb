module Admin
  class DataChecksController < BaseController
    def index
      @running = DataCheckRun.in_progress.exists?
      @run = DataCheckRun.finished.order(started_at: :desc).first
      @results = @run ? @run.results.index_by(&:check_key) : {}
      @deltas = @run ? DataChecks::Delta.for_run(@run) : {}
    end

    def show
      @check = DataChecks::Registry.find(params[:id])
      return head :not_found unless @check

      @run = DataCheckRun.finished.order(started_at: :desc).first
      @result = @run&.results&.find_by(check_key: @check::KEY)
      findings = @result ? @result.findings.includes(:record).order(:id) : DataCheckFinding.none
      @pagy, @findings = pagy(:offset, findings, limit: 50)
      @reasons = crawl_failure_reasons if @result && @check == DataChecks::CrawlFailures
      @attribution_decisions = attribution_decisions(@findings) if @check == DataChecks::SeriesAttribution
    end

    def create
      if DataCheckRun.in_progress.exists?
        redirect_to admin_data_checks_path, notice: "点検は実行中です"
      else
        DataCheckJob.perform_later("manual")
        redirect_to admin_data_checks_path, notice: "点検を開始しました。終わるまで数分かかることがあります"
      end
    end

    private

      # 帰属の誤りの候補ごとの、付け替えの判断待ち・要確認の行（finding の id → 判断の行）
      def attribution_decisions(findings)
        links = findings.map(&:record).compact
        ActiveRecord::Associations::Preloader.new(records: links.grep(AnimeSong), associations: :anime).call
        series_of = ->(link) { link.is_a?(SeriesSong) ? link.anime_series_id : link.anime.anime_series_id }

        decisions = AttributionDecision.where(song_id: links.map(&:song_id), result: %w[pending needs_review]).order(:id)
                                       .index_by { |d| [ d.song_id, d.anime_series_id ] }
        findings.each_with_object({}) do |finding, map|
          link = finding.record
          decision = link && decisions[[ link.song_id, series_of.call(link) ]]
          map[finding.id] = decision if decision
        end
      end

      # 失敗したクロール依頼を、理由の見出しごとに数える（多い順）
      def crawl_failure_reasons
        @result.findings.pluck(:detail)
               .map { |detail| DataChecks::CrawlFailures.reason_of(detail) }
               .tally.sort_by { |reason, count| [ -count, reason ] }
      end
  end
end
