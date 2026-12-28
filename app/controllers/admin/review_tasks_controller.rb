module Admin
  class ReviewTasksController < BaseController
    before_action :set_task, only: [ :show, :apply, :dismiss ]

    def index
      @counts = Reviews::Registry::KINDS.to_h { |kind| [ kind::KEY, counts_for(kind::KEY) ] }

      @kind = Reviews::Registry.find(params[:kind].to_s)
      @result = ReviewTask.results.key?(params[:result].to_s) ? params[:result] : "needs_review"
      tasks = @result == "needs_review" ? ReviewTask.needs_review : ReviewTask.where(result: @result)
      tasks = tasks.includes(:target).order(decided_at: :desc, id: :desc)
      tasks = tasks.where(kind: @kind::KEY) if @kind
      @pagy, @tasks = pagy(:offset, tasks, limit: 50)
      @proposal_animes = proposal_animes(@tasks)
    end

    def show
      @proposal_animes = proposal_animes([ @task ])
    end

    # 種類ごとの「一括で見直す」
    def create
      kind = Reviews::Registry.find(params[:kind].to_s)
      return head :not_found unless kind

      count = Reviews::Enqueuer.call(kind: kind::KEY, targets: kind.bulk_targets, trigger: :bulk)
      redirect_to admin_review_tasks_path, notice: "「#{kind::LABEL}」の見直しを #{count} 件積みました"
    end

    # 要確認の提案を、確度と最後の編集者の条件を外して適用する。種別などの検証は外さない
    def apply
      return redirect_to(admin_review_task_path(@task), alert: "要確認のタスクではありません") unless @task.result_needs_review?

      outcome = Reviews::Registry.fetch(@task.kind).apply(@task, @task.proposal || {}, user: current_user, force: true)
      if outcome.result == "needs_review"
        redirect_to admin_review_task_path(@task), alert: "適用できませんでした: #{outcome.reason}"
      else
        @task.update!(result: outcome.result, applied_changes: outcome.applied_changes, resolved_by_user: current_user)
        redirect_to admin_review_tasks_path(kind: @task.kind), notice: "提案を適用しました"
      end
    end

    def dismiss
      return redirect_to(admin_review_task_path(@task), alert: "要確認のタスクではありません") unless @task.result_needs_review?

      ActiveRecord::Base.transaction do
        @task.update!(result: :dismissed, resolved_by_user: current_user)
        # 却下も「調べ終えた」ことにして、一括の見直しや毎日の取りこぼし拾いで積み直さない
        @task.target.update!(classified_at: Time.current) if @task.target&.has_attribute?(:classified_at)
      end
      redirect_to admin_review_tasks_path(kind: @task.kind), notice: "提案を却下しました"
    end

    private

      def set_task
        @task = ReviewTask.find(params[:id])
      end

      def counts_for(kind)
        tasks = ReviewTask.where(kind:)
        {
          active: tasks.active.count,
          needs_review: tasks.needs_review.count,
          applied: tasks.where(result: "applied").count,
          failed: tasks.failed.count
        }
      end

      # 提案に出てくるアニメのタイトルを、行ごとに引かずにまとめて引く
      def proposal_animes(tasks)
        ids = tasks.flat_map do |task|
          proposal = task.proposal || {}
          [ proposal["anime_id"], *Array(proposal["relations"]).map { |r| r.is_a?(Hash) ? r["anime_id"] : nil } ]
        end
        Anime.where(id: ids.compact.map(&:to_i)).index_by(&:id)
      end
  end
end
