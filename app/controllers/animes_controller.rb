class AnimesController < ApplicationController
  self.analytics_tracked = true

  include Pagy::Method
  include WorksSearchMemory

  def index
    @q, @season = params.permit(:q, :season).values_at(:q, :season)
    search = Animes::WorkSearch.new(q: @q, season: @season)
    @pagy, works = pagy(:offset, search.relation, limit: 48)
    @cards = search.cards(works)
    @seasons = Anime.seasons_newest_first
    remember_works_search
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
