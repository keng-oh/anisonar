class AnimesController < ApplicationController
  self.analytics_tracked = true

  include Pagy::Method

  def index
    results = Anime.with_songs.includes(:anime_series)
    results = results.search(params[:q]) if params[:q].present?
    results = results.by_season(params[:season]) if params[:season].present?
    @pagy, @search_results = pagy(:offset, results.order(watchers_count: :desc), limit: 48)
    @seasons = Anime.distinct.pluck(:season).compact.sort.reverse
  end

  def show
    @anime = Anime.find(params[:id])
    @sections = Animes::SongSections.call(anime: @anime)
    @next_anime = next_in_series
  end

  private

    def next_in_series
      return unless @anime.anime_series

      animes = @anime.anime_series.animes.sort_by(&:series_sort_key)
      animes[animes.index(@anime) + 1]
    end
end
