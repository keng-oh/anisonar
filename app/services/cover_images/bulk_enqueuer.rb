module CoverImages
  # カバー画像の取得ジョブを、AniList のレート制限に合わせて間隔を空けて投入する。
  class BulkEnqueuer
    def self.call(...) = new(...).call

    def initialize(limit: nil, animes: Anime.cover_image_fetch_order.limit(limit))
      @animes = animes
    end

    # @return [Integer] 投入した件数
    def call
      @animes.each_with_index do |anime, i|
        CoverImageResolveJob.set(wait: i * Anilist::Client::REQUEST_INTERVAL).perform_later(anime.id)
      end
      @animes.size
    end
  end
end
