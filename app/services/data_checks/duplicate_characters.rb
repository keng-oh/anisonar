module DataChecks
  class DuplicateCharacters
    KEY = "duplicate_characters"
    LABEL = "キャラクターの重複の疑い"
    DESCRIPTION = "同じ作品・シリーズに、かっこの外の名前が同じキャラクターが複数いる（声優だけが違うものも含む。名前と所属アニメがどちらも同じものは「アーティスト名の重複」に出す）"

    def self.call = new.call

    def call
      artists = Artist.character.includes(:anime, :voice_actors).order(:id).to_a
      keys = artists.index_with { |artist| Artists::SameCharacterFinder::Key.for_artist(artist) }
      siblings = artists.group_by { |artist| [ work_of(artist), keys[artist].base ] }

      artists.filter_map do |artist|
        others = siblings[[ work_of(artist), keys[artist].base ]].reject { |other| other == artist || same_name?(artist, other) }
        next if others.empty?

        detail = others.map do |other|
          reason = keys[artist].voices_conflict?(keys[other]) ? "声優違い" : "表記違い"
          "#{reason}: #{other.name}（ID: #{other.id}）"
        end
        Finding.new(record: artist, label: artist.name, detail: detail.join("、"))
      end
    end

    private

      def work_of(artist)
        series_id = artist.anime&.anime_series_id
        series_id ? [ :series, series_id ] : [ :anime, artist.anime_id ]
      end

      # DuplicateArtistNames に出る組
      def same_name?(artist, other)
        artist.normalized_name == other.normalized_name && artist.anime_id == other.anime_id
      end
  end
end
