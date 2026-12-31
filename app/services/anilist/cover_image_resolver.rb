module Anilist
  # アニメタイトルで AniList を検索し、題名と放送年の合う作品のカバー画像 URL を anime.cover_image_url に保存する。
  # 試した日時も記録する。通信エラー（Client::Error）のときは何も記録せず、そのまま投げる。
  class CoverImageResolver
    def self.call(...) = new(...).call

    def initialize(anime:, client: Anilist::Client.new)
      @anime  = anime
      @client = client
    end

    def call
      image_url = find_image_url

      if image_url
        @anime.update!(cover_image_url: image_url, cover_image_attempted_at: Time.current)
      else
        # updated_at は変えない（サイトマップの更新日に使っている）
        @anime.update_column(:cover_image_attempted_at, Time.current)
      end
      image_url
    end

    private

    def find_image_url
      matches = @client.search_media(@anime.title).select { |media| MediaMatcher.match?(@anime, media) }
      # 放送年が分からないと同名のリメイクなどを区別できないので、候補が 1 つのときだけ使う
      return if @anime.season_year.blank? && matches.size > 1

      cover = matches.first&.dig("coverImage")
      cover&.dig("extraLarge").presence || cover&.dig("large").presence
    end
  end
end
