module Attributions
  # 1 曲の紐づけを、対象のシリーズの中だけで付け替える。
  # Songs::SaveService は曲のすべての紐づけを置き換えるため（ほかのシリーズの作品の紐づけまで消える）使わない
  class Reassigner
    class Changed < StandardError; end

    def self.call(...) = new(...).call

    def initialize(decision, entries, user:)
      @decision = decision
      @entries = entries
      @user = user
    end

    def call
      ActiveRecord::Base.transaction do
        song = @decision.song
        origin = origin_link(song)
        # 依頼から回答までの間に人が直していたら、その修正を優先する
        raise Changed, "依頼の後に紐づけが変わっていた" unless origin

        origin.destroy! unless @decision.from_anime_id && @entries.any? { |entry| entry[:anime_id] == @decision.from_anime_id }
        @entries.each do |entry|
          link = AnimeSong.find_or_initialize_by(song:, anime_id: entry[:anime_id])
          link.update!(song_type: entry[:song_type])
        end
        song.update!(updated_by_user: @user)
      end
    end

    private

      def origin_link(song)
        if @decision.from_anime_id
          AnimeSong.find_by(song:, anime_id: @decision.from_anime_id)
        else
          SeriesSong.find_by(song:, anime_series_id: @decision.anime_series_id)
        end
      end
  end
end
