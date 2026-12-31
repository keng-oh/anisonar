class AnimeSeriesController < ApplicationController
  self.analytics_tracked = true

  include WorksSearchMemory

  def show
    @series = AnimeSeries.find(params[:id])
    @overview = Animes::SeriesOverview.call(series: @series)
  end
end
