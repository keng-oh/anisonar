module Spotify
  # 曲を Spotify のトラックに紐づける。収録アルバムも分かれば一緒に保存し、照合失敗の記録を消す。
  class TrackLinker
    def self.call(...) = new(...).call

    # @param album_attributes [Hash, nil] { spotify_album_id:, name:, image_url:, release_date: }
    #   ID と名前が揃っていなければ、曲のアルバムは変えない
    def initialize(song:, track_id:, album_attributes: nil)
      @song             = song
      @track_id         = track_id
      @album_attributes = album_attributes || {}
    end

    # @return [PlatformLink]
    def call
      ApplicationRecord.transaction do
        save_album
        link = @song.platform_links.find_or_initialize_by(platform: :spotify)
        link.update!(platform_track_id: @track_id)
        @song.platform_link_attempts.spotify.delete_all
        link
      end
    end

    private

      def save_album
        return if @album_attributes[:spotify_album_id].blank? || @album_attributes[:name].blank?

        album = Album.find_or_create_by!(spotify_album_id: @album_attributes[:spotify_album_id]) do |a|
          a.assign_attributes(@album_attributes)
        end
        @song.update_columns(album_id: album.id)
      end
  end
end
