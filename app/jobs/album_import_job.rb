# 管理画面で指定された Spotify のアルバムを取り込む。
# 何度実行しても重複しないので、API のエラーなどは rescue せずに再試行に任せる（最終的な失敗は death_handlers が通知する）
class AlbumImportJob < ApplicationJob
  queue_as :ai_collection
  sidekiq_options retry: 3

  # 一部のトラックを保存できなかった。通知に出るのは message だけなので、どの曲かを message に入れる
  class TracksNotSaved < StandardError
    MAX_TITLES = 5

    def initialize(result)
      titles = result.failures.map { |failure| "「#{failure.title.presence || '曲名なし'}」" }
      rest = titles.size - MAX_TITLES
      super("アルバム「#{result.album.name}」の #{titles.size} 曲を取り込めませんでした: " \
            "#{titles.first(MAX_TITLES).join}#{" ほか #{rest} 曲" if rest.positive?}")
    end
  end

  def perform(spotify_album_id, anime_id, to_series, song_type, user_id)
    result = Albums::ImportService.call(
      spotify_album_id:, anime: Anime.find(anime_id), to_series:, song_type:, user: User.find(user_id)
    )
    Rails.logger.info "[AlbumImportJob] album=#{spotify_album_id} anime_id=#{anime_id} " \
                      "created=#{result.created_count} existing=#{result.existing_count} failed=#{result.failures.size}"
    return if result.failures.empty?

    result.failures.each { |failure| Rails.logger.warn "[AlbumImportJob] album=#{spotify_album_id} title=#{failure.title} error=#{failure.reason}" }
    Rails.error.report(TracksNotSaved.new(result), handled: false)
  end
end
