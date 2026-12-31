module Api
  module Admin
    class AnimeSeriesController < BaseController
      def index
        series = AnimeSeries.order(:name)
        series = series.search(params[:q]) if params[:q].present?
        render json: series.limit(20).map { |s|
          { id: s.id, name: s.name, name_en: s.name_en }
        }
      end
    end
  end
end
