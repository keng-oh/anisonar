module Artists
  # 連名の名前と、Spotify のトラックに並ぶアーティストを突き合わせる。
  #
  # 名前を区切った断片と、トラックのアーティストが1対1で対応するときだけ、その組を返す。
  # 隣り合う断片は、まとめて1人に対応させてよい（「MYTH & ROID feat. TK」の「MYTH」「ROID」）。
  # Spotify のトラックでは「MYTH & ROID」が1人として並ぶため、& がユニット名か区切りかがここで決まる。
  class JointCreditMatcher
    MIN_ARTISTS = 2

    def self.call(...) = new(...).call

    # @param track_artists [Array<Hash>] Spotify のトラックの artists（"id" と "name" を持つ）
    def initialize(name:, track_artists:)
      @name          = name
      @spans         = JointNameSplitter.spans(name)
      @track_artists = track_artists
    end

    # 並び順どおりに対応させる。順どおりに取れず、断片とアーティストが同じ数なら、順不同での対応も試す
    # @return [Array<Array(String, Hash)>, nil] 名前の中の表記とトラックのアーティストの組。対応が取れなければ nil
    def call
      return nil if @spans.empty? || @track_artists.size < MIN_ARTISTS

      in_order(0, 0) || (unordered if @spans.size == @track_artists.size)
    end

    private

      def in_order(span_i, artist_i)
        return [] if span_i == @spans.size && artist_i == @track_artists.size
        return nil if span_i == @spans.size || artist_i == @track_artists.size

        (span_i...@spans.size).each do |span_j|
          text = @name[@spans[span_i].from...@spans[span_j].to]
          next unless same_credit?(text, @track_artists[artist_i])

          rest = in_order(span_j + 1, artist_i + 1)
          return [ [ text, @track_artists[artist_i] ], *rest ] if rest
        end
        nil
      end

      def unordered
        remaining = @track_artists.dup
        @spans.map do |span|
          found = remaining.find { |a| same_credit?(span.text, a) }
          return nil unless found

          remaining.delete(found)
          [ span.text, found ]
        end
      end

      # 「アクア（雨宮天）」と Spotify の「アクア (CV: 雨宮 天)」を同じとみなす（空白・幅・「CV:」を無視）。
      # 名前が違っても、その Spotify ID を持つ既存のアーティストの名前が一致すれば同じとみなす（Eir Aoi など）
      def same_credit?(text, track_artist)
        NameNormalizer.credit_key(text) == NameNormalizer.credit_key(track_artist["name"]) ||
          Artist.where(spotify_artist_id: track_artist["id"], normalized_name: NameNormalizer.call(text)).exists?
      end
  end
end
