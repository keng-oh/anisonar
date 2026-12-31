class AnimeSeriesController < ApplicationController
  self.analytics_tracked = true

  include WorksSearchMemory

  def show
    @series = AnimeSeries.find(params[:id])
    @animes = @series.animes.sort_by(&:series_sort_key)

    @anime_songs_by_anime = AnimeSong
      .where(anime_id: @animes.map(&:id))
      .includes(:anime, song: [ :artist, :album, :platform_links ])
      .order(:song_type)
      .group_by(&:anime_id)

    @series_songs = @series.series_songs
      .includes(song: [ :artist, :album, :platform_links ])
      .order(:song_type)
  end
end
