module Albums
  # 曲のアーティストとトラックのアーティストが、声優とキャラクターの関係か、同じキャラクターの表記違いかを確かめる。
  # 曲名とシリーズが同じことは、呼び出し側で確かめておく
  class VoiceCreditMatcher
    def self.call(...) = new(...).call

    # @param track_artist [Hash] Spotify のトラックのアーティスト（"id" と "name" を持つ）
    # @param found_artist [Artist, nil] track_artist に当たる既存のアーティスト
    def initialize(artist:, track_artist:, found_artist:)
      @artist       = artist
      @track_name   = track_artist["name"]
      @track_id     = track_artist["id"]
      @found_artist = found_artist
    end

    # @return [Boolean]
    def call
      return false if joint_credit?

      sung_by_track_artist? || sung_by_song_artist? || same_character?
    end

    private

      # 未分解の連名（「アクア（雨宮天）、めぐみん（高橋李依）」）は、最後のかっこの声優だけの名義に見えてしまう
      def joint_credit? = @artist.joint? || JointNameSplitter.call(@artist.name).any?

      # 曲が「ユイ（LiSA）」、トラックが LiSA
      def sung_by_track_artist?
        voices_of(@artist).any? { |voice| same_voice?(voice, id: @track_id, name: @track_name) }
      end

      # 曲が雨宮天、トラックが「アクア (CV: 雨宮 天)」
      def sung_by_song_artist?
        voices = Artists::CreditNames.voice_candidates(@track_name)
        voices += voices_of(@found_artist) if @found_artist
        voices.any? { |voice| same_voice?(voice, id: @artist.spotify_artist_id, name: @artist.name) }
      end

      # 「アクア（雨宮天）」と「アクア」
      def same_character?
        return false if @artist.spotify_artist_id.present? && @artist.spotify_artist_id != @track_id

        key = Artists::SameCharacterFinder::Key
        key.for_artist(@artist).same_character?(key.for_name(@track_name))
      end

      def voices_of(artist) = Artists::CreditNames.voice_candidates(artist.name, voice_actors: artist.voice_actors)

      def same_voice?(voice, id:, name:)
        (voice[:id].present? && voice[:id] == id) || NameNormalizer.credit_key(voice[:name]) == NameNormalizer.credit_key(name)
      end
  end
end
