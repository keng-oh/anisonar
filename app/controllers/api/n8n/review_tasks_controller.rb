module Api
  module N8n
    class ReviewTasksController < BaseController
      # n8n の見直し用ワークフローが、処理待ちのタスクを判定の材料付きで取得する
      def index
        status = params[:status].presence || "pending"
        limit = (params[:limit].presence || 5).to_i.clamp(1, 20)

        tasks = ReviewTask.where(status:).order(:created_at).limit(limit).includes(:target)
        tasks = tasks.where(kind: params[:kind]) if params[:kind].present?

        render json: tasks.map { |task|
          { id: task.id, kind: task.kind, status: task.status, payload: Reviews::Registry.fetch(task.kind).payload(task) }
        }
      end

      # n8n が処理の進行状況（status・失敗時の error_message）を更新する
      def update
        task = ReviewTask.find(params[:id])
        if task.update(params.permit(:status, :error_message))
          render json: { id: task.id, status: task.status }
        else
          render json: { errors: task.errors.full_messages }, status: :unprocessable_entity
        end
      rescue ArgumentError => e # enum に無い status
        render json: { errors: [ e.message ] }, status: :unprocessable_entity
      end

      # n8n の判定を受け取って検証・適用する。外部 API を呼ばないので同期で処理する。
      # 判定の形は種類ごとに違うので、本文をそのまま種類のクラスに渡す
      def result
        task = ReviewTask.find(params[:id])
        Reviews::ResultImporter.call(task, request.request_parameters.except("review_task"))
        render json: { id: task.id, result: task.result, reason: task.reason }
      end
    end
  end
end
