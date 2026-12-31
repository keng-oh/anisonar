module Anilist
  # 付いている AniList の画像を、URL の作品 ID で引き直して照合し、違う作品のものを外す。
  class CoverImageVerifier
    # 例: .../anilistcdn/media/anime/cover/large/bx131681-5ooUqvqNtee1.jpg（接頭辞は bx / nx / b など）
    ANILIST_ID_PATTERN = %r{anilist\.co/.*/media/anime/cover/\w+/[a-z]*(\d+)[-.]}

    Result = Struct.new(:mismatched, :unverified_count, :errors)

    def self.call(...) = new(...).call

    def initialize(dry_run: false, client: Anilist::Client.new)
      @dry_run = dry_run
      @client  = client
    end

    def call
      result = Result.new([], 0, [])
      targets.each_slice(Anilist::Client::MAX_PER_PAGE).with_index do |slice, i|
        sleep Anilist::Client::REQUEST_INTERVAL if i.positive?
        verify(slice, result)
      rescue Anilist::Client::Error => e
        result.errors << e.message
      end
      result
    end

    private

    # [[anime, AniList の作品 ID], ...]
    def targets
      Anime.where("cover_image_url LIKE ?", "%anilist.co/%").order(:id).filter_map do |anime|
        id = anime.cover_image_url[ANILIST_ID_PATTERN, 1]
        [ anime, id.to_i ] if id
      end
    end

    def verify(slice, result)
      media_by_id = @client.media_by_ids(slice.map(&:last).uniq).index_by { |media| media["id"] }

      slice.each do |anime, id|
        media = media_by_id[id]
        # AniList から消えた ID は照合できないので、そのままにする
        next result.unverified_count += 1 unless media
        next if MediaMatcher.match?(anime, media)

        result.mismatched << [ anime, media ]
        # 次の回の取得で、まだ試していない作品として扱う
        anime.update!(cover_image_url: nil, cover_image_attempted_at: nil) unless @dry_run
      end
    end
  end
end
